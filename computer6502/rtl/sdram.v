`default_nettype none
`timescale 1ns/1ps

// Controller for the SDRAM inside the FPGA's package: 8 MB. It reads 1 to
// 16 words of 4 bytes in a row, and writes single bytes. Who may use it when: sdram_ports.v.
//
// `start` while `ready` is 1 starts an access. The words of a read come in `q`, one per clock
// in which `valid` is 1. They must all be in one row (1 KB). A write needs no answer: the
// controller keeps the address and the byte, and is `ready` again when it is over.
//
// THE CHIP: 4 banks of 2048 rows of 256 words of 32 bits. A row must be opened
// (ACTIVE) before a READ or WRITE in it, and closed (precharged) before another one is
// opened. Here every access opens the row and lets the chip close it by itself
// ("auto-precharge", A10 = 1 in the READ or WRITE).
//
// ITS CLOCK is ours, inverted (rtl/top.v). We change the wires on the rising edge of
// clk; the chip looks at them half a period later, when they are steady, and the same
// on the way back:
//
//   clk edge     E0        E1        E2        E3
//   READ         ACTIVE    READ      -         take the data
//   the chip          sees      sees      sends it, valid here ^
//   WRITE        ACTIVE    WRITE
//
// Longer reads: a READ in every clock from E1 on, and from E3 on a word in every clock.
//
// REFRESH: the memory cells are capacitors and leak. The chip wants 4096 refreshes in
// 64 ms, one every 393 clocks; here one is due every 384. It goes before the next access,
// which then waits 3 clocks more.
//
// RESET: only `por`, the power-on reset. Refresh goes on while the CPUs are in reset, so
// a program in RAM survives S1 and `reboot`.
//
// Times, one clock being 39.7 ns: row to column 1 clock, close a row 1, refresh 2,
// ACTIVE to ACTIVE 2, end of a write to the row being closed 3.
module sdram #(
    parameter [12:0] POWERUP = 13'd5100,   // clocks: the chip wants 200 us of quiet after power-on
    parameter [8:0]  REFRESH = 9'd384      // clocks
) (
    input  wire        clk,
    input  wire        por,
    output wire        ready,
    input  wire        start,
    input  wire        we,
    input  wire [22:0] adr,                // bank 2, row 11, column 8, byte 2
    input  wire [7:0]  d,
    input  wire [4:0]  len,                // read: words, 1 to 16
    output reg  [31:0] q,
    output reg         valid,
    // the chip
    output wire        sd_cke,
    output wire        sd_cs_n,
    output wire        sd_ras_n, sd_cas_n, sd_we_n,
    output reg  [1:0]  sd_ba,
    output reg  [10:0] sd_a,
    output reg  [3:0]  sd_dqm,             // 1 = leave this byte alone
    output reg  [31:0] sd_dq_o,
    output reg         sd_dq_oe,
    input  wire [31:0] sd_dq_i
);
    // Commands: {ras_n, cas_n, we_n}
    localparam [2:0] NOP = 3'b111, ACTIVE = 3'b011, READ = 3'b101, WRITE = 3'b100,
                     PRECHARGE = 3'b010, AUTOREFRESH = 3'b001, SETMODE = 3'b000;
    localparam [10:0] MODE    = 11'h020;   // one word at a time, data 2 clocks after READ
    localparam [10:0] A10     = 11'h400;   // PRECHARGE: all banks. READ, WRITE: auto-precharge

    localparam [2:0] INIT = 3'd0, IDLE = 3'd1, COLUMN = 3'd2, DRAIN = 3'd3;

    // (yosys 0.72 crashes when it re-encodes this one: leave it as written.)
    (* fsm_encoding = "none" *) reg [2:0] state;
    reg [2:0]  cmd;
    reg [12:0] init;                       // counts down through the start-up sequence
    reg [1:0]  busy;                       // clocks until the next ACTIVE or refresh may come
    reg [8:0]  timer;
    reg        due;                        // it is time for a refresh
    reg        we_r;                       // the access: we, column, byte in the word, data
    reg [7:0]  col, d_r;
    reg [1:0]  lane;
    reg [4:0]  left;                       // READs still to send
    reg [1:0]  sent;                       // a READ went out one, two clocks ago

    assign ready = (state == IDLE) && busy == 2'd0 && !due;

    initial cmd = NOP;                     // 0 would be a command, before the reset

    assign sd_cke  = 1'b1;
    assign sd_cs_n = 1'b0;
    assign {sd_ras_n, sd_cas_n, sd_we_n} = cmd;

    always @(posedge clk)
        if (por) begin
            state <= INIT;  init <= POWERUP + 13'd64;  cmd <= NOP;  busy <= 2'd0;
            timer <= 9'd0;  due <= 1'b0;  valid <= 1'b0;  sent <= 2'b00;  sd_dq_oe <= 1'b0;
            sd_dqm <= 4'b1111;
        end else begin
            cmd      <= NOP;               // unless something below says otherwise
            sent     <= {sent[0], 1'b0};
            valid    <= sent[1];
            if (sent[1]) q <= sd_dq_i;     // two clocks after its READ
            sd_dq_oe <= 1'b0;
            sd_dqm   <= 4'b0000;
            if (busy != 2'd0) busy <= busy - 2'd1;

            timer <= timer + 9'd1;
            if (timer == REFRESH - 9'd1) begin timer <= 9'd0; due <= 1'b1; end

            case (state)
                // Quiet, then: close all rows, 8 refreshes, set the mode.
                INIT: begin
                    init <= init - 13'd1;
                    sd_a <= A10;
                    if (init > 13'd64) sd_dqm <= 4'b1111;
                    if (init == 13'd60) cmd <= PRECHARGE;
                    if (init >= 13'd24 && init < 13'd56 && init[1:0] == 2'd0) cmd <= AUTOREFRESH;
                    if (init == 13'd12) begin cmd <= SETMODE; sd_a <= MODE; sd_ba <= 2'd0; end
                    if (init == 13'd0) state <= IDLE;
                end

                IDLE: if (busy == 2'd0) begin
                    if (due) begin cmd <= AUTOREFRESH; due <= 1'b0; busy <= 2'd2; end
                    else if (start) begin
                        cmd   <= ACTIVE;
                        sd_ba <= adr[22:21];
                        sd_a  <= adr[20:10];
                        {we_r, col, lane, d_r} <= {we, adr[9:0], d};
                        left  <= len;
                        state <= COLUMN;
                    end
                end

                COLUMN: begin
                    sd_a    <= (we_r || left == 5'd1 ? A10 : 11'd0) | {3'd0, col};
                    sd_dq_o <= {4{d_r}};
                    if (we_r) begin
                        cmd      <= WRITE;
                        sd_dqm   <= ~(4'b0001 << lane);
                        sd_dq_oe <= 1'b1;
                        busy     <= 2'd2;
                        state    <= IDLE;
                    end else begin
                        cmd     <= READ;
                        sent[0] <= 1'b1;
                        col     <= col + 8'd1;
                        left    <= left - 5'd1;
                        if (left == 5'd1) state <= DRAIN;
                    end
                end

                default: if (!sent[0]) state <= IDLE;      // DRAIN: the last words arrive
            endcase
        end
endmodule

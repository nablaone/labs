`default_nettype none
`timescale 1ns/1ps

// The cache between the bus and the SDRAM: the most recently used words, in block RAM.
// Without it the two cores together are no faster than one.
//
// It is behind the arbiter, so both cores (and a DMA master later) use the same one:
// there are no two copies that could differ, and locks work as before.
//
// DIRECT MAPPED, a line is one word of 4 bytes, the unit in which the SDRAM reads:
//
//   address   | tag              | index                  | byte |
//               which 8 KB of     which line of the cache   in the word
//               the SDRAM
//
// A word can only be in the line with its index. The line's tag says which of all the words
// with this index it is.
//
//   READ, hit    ACK after one clock, as fast as a block RAM
//   READ, miss   the word comes from the SDRAM and replaces the line: 5 clocks, or more if
//                the SDRAM has something else to do
//   WRITE        goes to the SDRAM always ("write-through"), so the SDRAM is never out of
//                date. ACK after one clock: the CPU doesn't wait for the SDRAM, only
//                the next miss or write may have to. If the word is in the cache, it is
//                changed there too; if not, it isn't fetched.
//
// Reset: a CPU reset changes nothing here. After power-on all lines are marked empty, during
// the SDRAM's own start-up time.
module wb_cache #(
    parameter integer INDEX = 11           // 2**INDEX lines of 4 bytes: 8 KB
) (
    input  wire        clk,
    input  wire        por,
    input  wire        wb_stb_i,
    input  wire        wb_we_i,
    input  wire [22:0] wb_adr_i,
    input  wire [7:0]  wb_dat_i,
    output wire [7:0]  wb_dat_o,
    output wire        wb_ack_o,
    // the SDRAM, through sdram_ports.v
    output wire        ram_req,
    input  wire        ram_ack,            // accepted, in this clock
    input  wire [31:0] ram_q,
    input  wire        ram_valid
);
    localparam integer LINES = 1 << INDEX, TAG = 21 - INDEX;

    reg [7:0]   byte0 [0:LINES-1], byte1 [0:LINES-1], byte2 [0:LINES-1], byte3 [0:LINES-1];
    reg [TAG:0] tags  [0:LINES-1] /* verilator public_flat_rw */;     // at the top: line is valid

    localparam [1:0] IDLE = 2'd0, LOOK = 2'd1, FILL = 2'd2, CLEAR = 2'd3;
    reg [1:0]       state;
    reg [INDEX-1:0] clear;                 // the line that is being marked empty

    // ---- the block RAMs: one address for all; a write or a read in every clock ----
    wire [INDEX-1:0] index = (state == CLEAR) ? clear : wb_adr_i[INDEX+1:2];
    wire [TAG-1:0]   tag   = wb_adr_i[22:INDEX+2];
    wire [1:0]       lane  = wb_adr_i[1:0];
    wire             fill  = (state == FILL) && ram_valid;
    wire             store;                // change one byte
    wire [3:0]       wr    = fill ? 4'b1111 : store ? 4'b0001 << lane : 4'b0000;
    wire [31:0]      new_q = fill ? ram_q : {4{wb_dat_i}};
    reg  [31:0]      q;                    // the line as it was at the last clock edge
    reg  [TAG:0]     q_tag;
    always @(posedge clk) begin
        if (wr[0]) byte0[index] <= new_q[7:0];
        if (wr[1]) byte1[index] <= new_q[15:8];
        if (wr[2]) byte2[index] <= new_q[23:16];
        if (wr[3]) byte3[index] <= new_q[31:24];
        if (fill || state == CLEAR) tags[index] <= {state != CLEAR, tag};
        q     <= {byte3[index], byte2[index], byte1[index], byte0[index]};
        q_tag <= tags[index];
    end

    // ---- LOOK: q and q_tag belong to the address on the bus ----
    wire look  = (state == LOOK) && wb_stb_i;
    wire hit   = (q_tag == {1'b1, tag});
    wire r_hit = look && !wb_we_i && hit;
    assign ram_req = look && (wb_we_i || !hit);
    wire wrote = ram_ack && wb_we_i;
    assign store = wrote && hit;

    reg filled;                            // ram_q is the answer
    assign wb_ack_o = r_hit || wrote || filled;
    wire [31:0] word = filled ? ram_q : q;
    assign wb_dat_o = word[8 * lane +: 8];

    always @(posedge clk)
        if (por) begin state <= CLEAR;  clear <= {INDEX{1'b0}};  filled <= 1'b0; end
        else begin
            filled <= 1'b0;
            case (state)
                CLEAR: begin
                    clear <= clear + 1'b1;
                    if (&clear) state <= IDLE;
                end
                // (During the ACK of a miss, STB is still the old one.)
                IDLE: if (wb_stb_i && !filled) state <= LOOK;
                LOOK: if (!wb_stb_i || r_hit || wrote) state <= IDLE;
                      else if (ram_ack)                state <= FILL;
                FILL: if (ram_valid) begin filled <= 1'b1; state <= IDLE; end
            endcase
        end
endmodule

`default_nettype none
`timescale 1ns/1ps

// A small GPU: line drawing in hardware, several drawing cores in parallel.
//
//          APB (registers)
//   CPU ----------------> [ command FIFO ] --> dispatcher --> engine 0 --+
//                          256 lines             (next line   engine 1 --+--> bank arbiters
//                                                 to a free   engine 2 --+       |
//                                                 engine)     engine 3 --+       v
//                                                                         [ VRAM: banks ]
//                                                                                |
//                                                       VGA <-- scan-out <-------+
//
// The GPU owns its memory (VRAM): the CPU never touches pixels, it only sends
// commands - "a line from (x0,y0) to (x1,y1)". Drawing and display happen
// inside the GPU, off the CPU's bus. That is the split every real GPU makes.
//
// THE MEMORY WALL. Each engine draws one pixel per clock - if the memory lets
// it. A memory port takes one write per clock. With one port (BANKS = 1),
// four engines take turns and together draw no faster than one. So the VRAM
// is cut into BANKS banks, each with its own write port, and a pixel's bank
// comes from its coordinates:
//
//   bank = (x + 2y) mod 4,   address in the bank = y * 80 + x / 4
//
// Four neighbours in a row are in four different banks (so the scan-out reads
// four pixels at once, one from each). The "+ 2y" skews the banks from row to
// row, so that vertical and diagonal lines also move from bank to bank,
// instead of staying in one (with bank = x mod 4 a vertical line would).
// Two engines that want the same bank in the same clock: one waits (a stall).
//
// Registers (APB, $D400):
//   0  X0L    write: x0, low byte              read: commands in the FIFO (0-255)
//   1  X0H    write: x0, bit 8
//   2  Y0     write: y0
//   3  X1L    write: x1, low byte
//   4  X1H    write: x1, bit 8
//   5  Y1     write: y1 - and the line goes into the FIFO
//   6  STATUS read: bit 0 FIFO full (don't write Y1), bit 1 busy (lines waiting or being drawn)
//   7  CTRL   bit 0 HOLD: the dispatcher waits (lines queue up in the FIFO)
// Coordinates are not clipped: 0 <= x <= 319, 0 <= y <= 199, please.
//
// Display: 320x200 on VGA 640x480 (each pixel doubled, 40 black lines above
// and below), as in lessons 15-19.
module gpu #(
    parameter ENGINES = 4,             // 1 to 4
    parameter BANKS   = 4              // 1 or 4
) (
    input  wire        clk,
    input  wire        rst,
    // APB slave
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [2:0]  paddr,
    input  wire [7:0]  pwdata,
    output reg  [7:0]  prdata,
    output wire        pready,
    // VGA
    output reg         vga_hsync,
    output reg         vga_vsync,
    output wire        vga_pixel
);
    localparam integer DEPTH = 64000 / BANKS;
    localparam integer AW    = (BANKS == 1) ? 16 : 14;

    // ---- registers and the command FIFO ------------------------------------------
    reg  [8:0]  x0, x1;
    reg  [7:0]  y0;                    // (y1 is the byte that pushes)
    reg         hold;
    reg  [33:0] fifo [0:255];          // {x0, y0, x1, y1}
    reg  [7:0]  wptr, rptr;
    reg  [8:0]  count;
    wire        full  = (count == 9'd256);
    wire        empty = (count == 9'd0);

    wire [ENGINES-1:0] busy;
    wire        busy_any = !empty || (|busy);

    wire        push = psel && penable && pwrite && paddr == 3'd5 && !full;
    // dispatch: the line at the head of the FIFO goes to the first free engine
    reg  [ENGINES-1:0] start;
    reg         pop;
    integer     e;
    always @(*) begin
        start = 0;
        pop   = 1'b0;
        for (e = ENGINES - 1; e >= 0; e = e - 1)
            if (!busy[e]) start = 1 << e;          // the lowest free one wins
        if (empty || hold) start = 0;
        pop = |start;
    end
    wire [33:0] head = fifo[rptr];

    always @(posedge clk)
        if (rst) begin
            wptr <= 8'd0; rptr <= 8'd0; count <= 9'd0; hold <= 1'b0;
        end else begin
            if (psel && penable && pwrite)
                case (paddr)
                    3'd0: x0[7:0] <= pwdata;
                    3'd1: x0[8]   <= pwdata[0];
                    3'd2: y0      <= pwdata;
                    3'd3: x1[7:0] <= pwdata;
                    3'd4: x1[8]   <= pwdata[0];
                    3'd7: hold    <= pwdata[0];
                    default: ;
                endcase
            if (push) begin
                fifo[wptr] <= {x0, y0, x1, pwdata};
                wptr <= wptr + 8'd1;
            end
            if (pop) rptr <= rptr + 8'd1;
            count <= count + {8'd0, push} - {8'd0, pop};
        end

    assign pready = 1'b1;
    always @(*)
        case (paddr)
            3'd0:    prdata = count[8] ? 8'hFF : count[7:0];
            3'd6:    prdata = {6'd0, busy_any, full};
            3'd7:    prdata = {7'd0, hold};
            default: prdata = 8'h00;
        endcase

    // ---- the drawing cores -------------------------------------------------------
    wire [ENGINES-1:0] req;
    reg  [ENGINES-1:0] gnt;
    wire [8:0] px [0:ENGINES-1];
    wire [7:0] py [0:ENGINES-1];

    genvar g;
    generate
        for (g = 0; g < ENGINES; g = g + 1) begin : core
            line_engine u_eng (.clk(clk), .rst(rst), .start(start[g]),
                               .x0(head[33:25]), .y0(head[24:17]), .x1(head[16:8]), .y1(head[7:0]),
                               .busy(busy[g]), .req(req[g]), .px(px[g]), .py(py[g]), .gnt(gnt[g]));
        end
    endgenerate

    // where a pixel lives: which bank, and where in it
    /* verilator lint_off UNUSEDSIGNAL */
    function [1:0] bank_of(input [8:0] x, input [7:0] y);
        bank_of = (BANKS == 1) ? 2'd0 : x[1:0] + {y[0], 1'b0};
    endfunction
    function [15:0] addr_of(input [8:0] x, input [7:0] y);
        addr_of = (BANKS == 1) ? {8'd0, y} * 16'd320 + {7'd0, x}
                               : {8'd0, y} * 16'd80  + {9'd0, x[8:2]};
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */

    // ---- the bank arbiters: per bank, the lowest-numbered engine that asks gets it
    reg  [3:0]       b_we;             // (always 4 wide; with BANKS = 1 only bank 0 is used)
    reg  [15:0]      b_addr [0:3];
    integer b, j;
    always @(*) begin
        for (b = 0; b < 4; b = b + 1) begin b_we[b] = 1'b0; b_addr[b] = 16'd0; end
        gnt = 0;
        for (j = 0; j < ENGINES; j = j + 1)
            if (req[j] && !b_we[bank_of(px[j], py[j])]) begin
                gnt[j] = 1'b1;
                b_we[bank_of(px[j], py[j])]   = 1'b1;
                b_addr[bank_of(px[j], py[j])] = addr_of(px[j], py[j]);
            end
    end

    // ---- VRAM ----------------------------------------------------------------------
    wire [3:0]       q;
    wire [15:0]      rd_addr;
    generate
        for (g = 0; g < BANKS; g = g + 1) begin : bank
            vram_bank #(.DEPTH(DEPTH), .AW(AW)) u_bank (.clk(clk),
                .a_addr(rd_addr[AW-1:0]), .a_q(q[g]),
                .b_we(b_we[g]), .b_addr(b_addr[g][AW-1:0]));
        end
        if (BANKS == 1) begin : no_banks
            assign q[3:1] = 3'd0;
            wire unused_b = &{1'b0, b_we[3:1], b_addr[1], b_addr[2], b_addr[3]};
        end
    endgenerate

    // ---- scan-out: VGA 640x480 ----------------------------------------------------
    // The counters say which screen pixel is next; the VRAM answers a clock
    // later, so the sync outputs are delayed by a clock too: all three stay lined up.
    reg  [9:0] h, v;
    wire       pic   = (h < 10'd640) && (v >= 10'd40) && (v < 10'd440);
    wire [8:0] sx    = h[9:1];                               // 0..319
    wire [7:0] sy    = v[8:1] - 8'd20;                       // (v - 40) / 2
    assign     rd_addr = addr_of(sx, sy);
    reg        pic_d;
    reg  [1:0] sel_d;

    always @(posedge clk)
        if (rst) begin
            h <= 10'd0; v <= 10'd0; vga_hsync <= 1'b1; vga_vsync <= 1'b1; pic_d <= 1'b0;
        end else begin
            h <= (h == 10'd799) ? 10'd0 : h + 10'd1;
            if (h == 10'd799) v <= (v == 10'd524) ? 10'd0 : v + 10'd1;
            vga_hsync <= !(h >= 10'd656 && h < 10'd752);
            vga_vsync <= !(v >= 10'd490 && v < 10'd492);
            pic_d     <= pic;
            sel_d     <= bank_of(sx, sy);
        end
    assign vga_pixel = pic_d && q[sel_d];

    wire unused = &{1'b0, pwdata[7:1], rd_addr};
endmodule

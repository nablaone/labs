`default_nettype none
`timescale 1ns/1ps

// The GPU from 21, on Wishbone, with points and characters.
//
//                                                 +--> line engine 0..3 --+
//   Wishbone --> registers --> [ command FIFO ] --+    (lines, points)    +--> bank arbiters
//                                 256 deep        +--> character engine --+         |
//                                                                              [ VRAM: 4 banks ]
//                                                                                   |
//                                              hsync, vsync, de, pixel <-- scan-out +
//
// Registers ($6100):
//   0  X0L     x0, low byte                     read: commands waiting (up to 255)
//   1  X0H     x0, bit 8
//   2  Y0      y0
//   3  X1L     x1, low byte
//   4  X1H     x1, bit 8
//   5  Y1      y1, and send a LINE (x0,y0)-(x1,y1)
//   6  STATUS  read: bit 0 FIFO full (don't send), bit 1 busy (commands waiting or being drawn)
//   7  CTRL    bit 0 HOLD: commands queue up, nothing is drawn
//   8  POINT   y, and send a POINT (x0,y)
//   9  CHAR    character code, and send a CHARACTER at (x0,y0); then x0 += 8,
//              so a string is: x0, y0, then one write per character
//  10  MODE    bit 0 OPAQUE: characters also clear their background
//              bit 1 ERASE:  lines and points clear pixels instead of setting them
// Everything is clipped: pixels outside 320x200 are not written.
//
// ORDER. Commands start in the order they were sent, but the engines work in
// parallel, so a later command can finish first. That matters only when an
// opaque character or an erased line overlaps something else: wait for busy = 0 in between.
// (Characters among themselves stay in order: there is one character engine.)
//
// The registers are loaded one byte at a time, so only one core may use them
// (core 1 in this computer) or the cores must take turns with a lock.
//
// VRAM banks as in 21: bank = (x + 2y) mod 4, address = y * 80 + x / 4.
module wb_gpu #(
    parameter ENGINES = 4              // line engines, 1 to 4
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        vid_rst,        // resets only the scan-out: a CPU reset must not
                                       // interrupt the monitor's signal
    // Wishbone slave
    input  wire        wb_stb_i,
    input  wire        wb_we_i,
    input  wire [3:0]  wb_adr_i,
    input  wire [7:0]  wb_dat_i,
    output reg  [7:0]  wb_dat_o,
    output reg         wb_ack_o,
    // display, 640x480 timing
    output reg         vid_hsync,
    output reg         vid_vsync,
    output reg         vid_de,         // inside the 640x480 picture
    output wire        vid_pixel
);
    // Everything that writes pixels has an index in busy, start, req, gnt, px, py, pd:
    //   0 .. ENGINES-1   the line engines
    //   CHAR_ENG         the character engine, the last one
    localparam CHAR_ENG = ENGINES;
    localparam N        = ENGINES + 1;     // all of them

    // ---- registers -----------------------------------------------------------------
    reg  [8:0] x0, x1;
    reg  [7:0] y0;
    reg        hold, opaque, erase;

    wire access  = wb_stb_i && !wb_ack_o;
    wire wr      = access && wb_we_i;
    wire full;
    wire wr_line  = wr && wb_adr_i == 4'd5;
    wire wr_point = wr && wb_adr_i == 4'd8;
    wire wr_char  = wr && wb_adr_i == 4'd9;
    wire push     = (wr_line || wr_point || wr_char) && !full;

    // A command, 36 bits: {character?, opaque or erase, x0, y0, x1, y1}. A point is a line
    // that ends where it starts. A character's code travels in y1.
    wire [35:0] cmd = wr_char  ? {1'b1, opaque, x0, y0,       9'd0, wb_dat_i} :
                      wr_point ? {1'b0, erase,  x0, wb_dat_i, x0,   wb_dat_i} :
                                 {1'b0, erase,  x0, y0,       x1,   wb_dat_i};

    always @(posedge clk)
        if (rst) begin
            hold <= 1'b0;  opaque <= 1'b0;  erase <= 1'b0;
            x0 <= 9'd0;  y0 <= 8'd0;  x1 <= 9'd0;
        end else if (wr)
            case (wb_adr_i)
                4'd0:  x0[7:0] <= wb_dat_i;
                4'd1:  x0[8]   <= wb_dat_i[0];
                4'd2:  y0      <= wb_dat_i;
                4'd3:  x1[7:0] <= wb_dat_i;
                4'd4:  x1[8]   <= wb_dat_i[0];
                4'd7:  hold    <= wb_dat_i[0];
                4'd9:  if (push) x0 <= x0 + 9'd8;
                4'd10: {erase, opaque} <= wb_dat_i[1:0];
                default: ;
            endcase

    // ---- the command FIFO, in a block RAM ---------------------------------------------
    // The RAM answers a clock after the address, so the next command is read ahead
    // into `head`; head_valid says it is there.
    reg  [35:0] fifo [0:255];
    reg  [35:0] head;
    reg         head_valid;
    reg  [7:0]  wptr, rptr;
    reg  [8:0]  count;                 // in the RAM, not counting head
    wire        pop;
    wire        load = (count != 9'd0) && (!head_valid || pop);
    assign      full = count[8];

    always @(posedge clk) if (push) fifo[wptr] <= cmd;
    always @(posedge clk) if (load) head <= fifo[rptr];
    always @(posedge clk)
        if (rst) begin
            wptr <= 8'd0;  rptr <= 8'd0;  count <= 9'd0;  head_valid <= 1'b0;
        end else begin
            if (push) wptr <= wptr + 8'd1;
            if (load) rptr <= rptr + 8'd1;
            count <= count + {8'd0, push} - {8'd0, load};
            if (load)     head_valid <= 1'b1;
            else if (pop) head_valid <= 1'b0;
        end

    // ---- the dispatcher: the command at the head goes to a free engine -------------------
    wire [N-1:0] busy;
    reg  [N-1:0] start;
    wire         is_char = head[35];
    integer      e;
    always @(*) begin
        start = {N{1'b0}};
        if (head_valid && !hold) begin
            if (is_char) start[CHAR_ENG] = !busy[CHAR_ENG];
            else for (e = ENGINES - 1; e >= 0; e = e - 1)
                if (!busy[e]) begin start = {N{1'b0}}; start[e] = 1'b1; end   // the lowest free one
        end
    end
    assign pop = |start;
    wire   busy_any = (count != 9'd0) || head_valid || (|busy);

    // ---- register reads -------------------------------------------------------------------
    always @(posedge clk)
        if (rst) wb_ack_o <= 1'b0;
        else begin
            wb_ack_o <= access;
            if (access)
                case (wb_adr_i)
                    4'd0:    wb_dat_o <= full ? 8'hFF : count[7:0];
                    4'd6:    wb_dat_o <= {6'd0, busy_any, full};
                    4'd7:    wb_dat_o <= {7'd0, hold};
                    4'd10:   wb_dat_o <= {6'd0, erase, opaque};
                    default: wb_dat_o <= 8'h00;
                endcase
        end

    // ---- the engines ---------------------------------------------------------------------
    wire [N-1:0] req, pd;
    reg  [N-1:0] gnt;
    wire [8:0]   px [0:N-1];
    wire [7:0]   py [0:N-1];

    genvar g;
    generate
        for (g = 0; g < ENGINES; g = g + 1) begin : core
            line_engine u_eng (.clk(clk), .rst(rst), .start(start[g]),
                               .x0(head[33:25]), .y0(head[24:17]), .x1(head[16:8]), .y1(head[7:0]),
                               .busy(busy[g]), .req(req[g]), .px(px[g]), .py(py[g]), .gnt(gnt[g]));
            reg pen;                                   // 1: set pixels, 0: erase
            always @(posedge clk) if (start[g]) pen <= !head[34];
            assign pd[g] = pen;
        end
    endgenerate

    char_engine u_char (.clk(clk), .rst(rst), .start(start[CHAR_ENG]),
                        .x(head[33:25]), .y(head[24:17]), .code(head[6:0]), .opaque(head[34]),
                        .busy(busy[CHAR_ENG]), .req(req[CHAR_ENG]), .px(px[CHAR_ENG]), .py(py[CHAR_ENG]),
                        .pd(pd[CHAR_ENG]), .gnt(gnt[CHAR_ENG]));

    // ---- where a pixel lives ----------------------------------------------------------------
    function [1:0] bank_of(input [1:0] x, input y);
        bank_of = x + {y, 1'b0};
    endfunction
    function [13:0] addr_of(input [6:0] xdiv4, input [7:0] y);
        addr_of = {y, 6'd0} + {2'd0, y, 4'd0} + {7'd0, xdiv4};       // y * 80 + x / 4
    endfunction

    // ---- bank arbiters: per bank, the lowest-numbered engine that asks gets it ----------------
    reg  [3:0]  b_taken, b_we, b_d;
    reg  [13:0] b_addr [0:3];
    reg  [1:0]  bk;
    integer b, j;
    always @(*) begin
        for (b = 0; b < 4; b = b + 1) b_addr[b] = 14'd0;
        b_taken = 4'd0;  b_we = 4'd0;  b_d = 4'd0;
        gnt = {N{1'b0}};
        bk  = 2'd0;
        for (j = 0; j < N; j = j + 1) begin
            bk = bank_of(px[j][1:0], py[j][0]);
            if (req[j] && !b_taken[bk]) begin
                gnt[j]      = 1'b1;
                b_taken[bk] = 1'b1;
                b_we[bk]    = (px[j] < 9'd320) && (py[j] < 8'd200);     // clipped: granted, not written
                b_d[bk]     = pd[j];
                b_addr[bk]  = addr_of(px[j][8:2], py[j]);
            end
        end
    end

    // ---- VRAM ----------------------------------------------------------------------------------
    wire [3:0]  q;
    wire [13:0] rd_addr;
    generate
        for (g = 0; g < 4; g = g + 1) begin : bank
            vram_bank u_bank (.clk(clk), .a_addr(rd_addr), .a_q(q[g]),
                              .b_we(b_we[g]), .b_addr(b_addr[g]), .b_d(b_d[g]));
        end
    endgenerate

    // ---- scan-out: 640x480, every pixel doubled, 40 blank lines above and below -----------------
    // VRAM answers a clock after the address, so everything else is a clock late too.
    reg  [9:0] h, v;
    wire       pic = (h < 10'd640) && (v >= 10'd40) && (v < 10'd440);
    wire [8:0] sx  = h[9:1];
    wire [7:0] sy  = v[8:1] - 8'd20;
    assign     rd_addr = addr_of(sx[8:2], sy);
    reg        pic_d;
    reg  [1:0] sel_d;

    always @(posedge clk)
        if (vid_rst) begin
            h <= 10'd0;  v <= 10'd0;
            vid_hsync <= 1'b1;  vid_vsync <= 1'b1;  vid_de <= 1'b0;  pic_d <= 1'b0;  sel_d <= 2'd0;
        end else begin
            h <= (h == 10'd799) ? 10'd0 : h + 10'd1;
            if (h == 10'd799) v <= (v == 10'd524) ? 10'd0 : v + 10'd1;
            vid_hsync <= !(h >= 10'd656 && h < 10'd752);
            vid_vsync <= !(v >= 10'd490 && v < 10'd492);
            vid_de    <= (h < 10'd640) && (v < 10'd480);
            pic_d     <= pic;
            sel_d     <= bank_of(sx[1:0], sy[0]);
        end
    assign vid_pixel = pic_d && q[sel_d];
endmodule

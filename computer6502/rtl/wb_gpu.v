`default_nettype none
`timescale 1ns/1ps

// The GPU on Wishbone: lines, points and characters, 320x200 with 256 colours.
//
//   Wishbone --> registers --> [ command FIFO ] --+--> line engine ------+
//                                 256 deep        +--> character engine -+--> one pixel
//                                                                               |
//                                             the SDRAM (sdram_ports.v)  <------+
//                                                 |
//   hsync, vsync, de, pixel <-- scan-out <-- [ line buffer: 2 lines ]
//
// THE PICTURE is in the SDRAM, one byte per pixel, 512 bytes from one row to the next (320
// are used). So a pixel's address needs no arithmetic:
//
//   PICTURE | y (8 bits) | x (9 bits)
//
// A byte is a colour: 3 bits red, 3 green, 2 blue, from the top.
//
// Registers ($F100):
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
//              bit 1 ERASE:  lines and points are drawn in the background colour
//  11  COLOR   colour of what is drawn from now on      after a reset: white
//  12  BACK    background colour, and the border's       after a reset: dark blue
// Everything is clipped: pixels outside 320x200 are not written.
//
// ORDER. Commands are drawn one after the other, in the order they were sent. `busy` = 0: all
// of it is in the picture.
//
// The registers are loaded one byte at a time, so only one core may use them or the cores
// must take turns with a lock.
module wb_gpu #(
    parameter [5:0] PICTURE = 6'b010000        // the upper address bits: $200000, bank 1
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
    // SDRAM: pixels to write
    output reg         draw_req,
    output reg  [22:0] draw_adr,
    output reg  [7:0]  draw_d,
    input  wire        draw_ack,
    // SDRAM: lines to show, 16 words at a time
    output wire        scan_req,
    output wire [22:0] scan_adr,
    input  wire        scan_ack,
    input  wire        scan_valid,
    input  wire [31:0] scan_q,
    // display, 640x480 timing
    output reg         vid_hsync,
    output reg         vid_vsync,
    output reg         vid_de,         // inside the 640x480 picture
    output wire [7:0]  vid_pixel
);
    // ---- registers -----------------------------------------------------------------
    reg  [8:0] x0, x1;
    reg  [7:0] y0, color, back;
    reg        hold, opaque, erase;

    wire access  = wb_stb_i && !wb_ack_o;
    wire wr      = access && wb_we_i;
    wire full;
    wire wr_line  = wr && wb_adr_i == 4'd5;
    wire wr_point = wr && wb_adr_i == 4'd8;
    wire wr_char  = wr && wb_adr_i == 4'd9;
    wire push     = (wr_line || wr_point || wr_char) && !full;

    // A command, 44 bits: {character?, opaque, colour, x0, y0, x1, y1}. A point is a line that
    // ends where it starts. A character's code travels in y1, its background colour in x1.
    wire [7:0]  pen = erase ? back : color;
    wire [43:0] cmd = wr_char  ? {1'b1, opaque, color, x0, y0,       1'b0, back, wb_dat_i} :
                      wr_point ? {1'b0, 1'b0,   pen,   x0, wb_dat_i, x0,         wb_dat_i} :
                                 {1'b0, 1'b0,   pen,   x0, y0,       x1,         wb_dat_i};

    always @(posedge clk)
        if (rst) begin
            hold <= 1'b0;  opaque <= 1'b0;  erase <= 1'b0;
            x0 <= 9'd0;  y0 <= 8'd0;  x1 <= 9'd0;
            color <= 8'hFF;  back <= 8'h01;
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
                4'd11: color   <= wb_dat_i;
                4'd12: back    <= wb_dat_i;
                default: ;
            endcase

    // ---- the command FIFO, in block RAM -----------------------------------------------
    // The RAM answers a clock after the address, so the next command is read ahead
    // into `head`; head_valid says it is there.
    reg  [43:0] fifo [0:255];
    reg  [43:0] head;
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

    // ---- the command at the head goes to its engine when the one before is finished ---------
    wire line_busy, char_busy;
    wire is_char    = head[43];
    assign pop      = head_valid && !hold && !line_busy && !char_busy;
    wire start_line = pop && !is_char;
    wire start_char = pop && is_char;
    reg  [7:0] ink, paper;                 // the running command's colours
    always @(posedge clk) if (pop) {ink, paper} <= {head[41:34], head[15:8]};
    wire busy_any   = (count != 9'd0) || head_valid || line_busy || char_busy || draw_req;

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
                    4'd11:   wb_dat_o <= color;
                    4'd12:   wb_dat_o <= back;
                    default: wb_dat_o <= 8'h00;
                endcase
        end

    // ---- the engines: only one is busy at a time -------------------------------------------
    wire       line_req, char_req, char_on;
    wire [8:0] line_x, char_x;
    wire [7:0] line_y, char_y;
    wire       gnt = !draw_req;            // the pixel register below is free

    line_engine u_line (.clk(clk), .rst(rst), .start(start_line),
                        .x0(head[33:25]), .y0(head[24:17]), .x1(head[16:8]), .y1(head[7:0]),
                        .busy(line_busy), .req(line_req), .px(line_x), .py(line_y), .gnt(gnt));

    char_engine u_char (.clk(clk), .rst(rst), .start(start_char),
                        .x(head[33:25]), .y(head[24:17]), .code(head[6:0]), .opaque(head[42]),
                        .busy(char_busy), .req(char_req), .px(char_x), .py(char_y),
                        .pd(char_on), .gnt(gnt));

    // ---- the pixel that waits for the SDRAM --------------------------------------------------
    wire [8:0] px = char_busy ? char_x : line_x;
    wire [7:0] py = char_busy ? char_y : line_y;
    always @(posedge clk)
        if (rst) draw_req <= 1'b0;
        else if (draw_req) begin
            if (draw_ack) draw_req <= 1'b0;
        end else begin
            draw_req <= (line_req || char_req) && px < 9'd320 && py < 8'd200;    // clipped
            draw_adr <= {PICTURE, py, px};
            draw_d   <= (char_busy && !char_on) ? paper : ink;
        end

    // ---- scan-out: 640x480, every pixel doubled, 40 blank lines above and below ----------------
    // Each row of the picture is shown twice, for 1600 clocks. In that time the next one is
    // fetched into the other half of the line buffer: 5 times 16 words. That takes about 110
    // clocks, so there is a lot of time to spare.
    reg  [9:0] h, v;
    wire       pic = (h < 10'd640) && (v >= 10'd40) && (v < 10'd440);
    wire [8:0] sx  = h[9:1];
    wire       odd = v[1];                 // the picture's row (v - 40) / 2 is an odd one

    reg  [7:0] row;                        // the row that is being fetched
    reg  [2:0] ask;                        // which 16 words to ask for; 5 = all of them asked for
    reg  [6:0] got;                        // words that have arrived
    assign scan_req = (ask != 3'd5);
    assign scan_adr = {PICTURE, row, ask, 6'd0};
    always @(posedge clk)
        if (vid_rst) begin row <= 8'd0;  ask <= 3'd5;  got <= 7'd0; end
        else if (h == 10'd0 && !v[0] && v >= 10'd38 && v < 10'd438) begin
            row <= v[8:1] - 8'd19;  ask <= 3'd0;  got <= 7'd0;
        end else begin
            if (scan_ack)   ask <= ask + 3'd1;
            if (scan_valid) got <= got + 7'd1;
        end

    reg [31:0] lines [0:255];
    reg [31:0] q;
    always @(posedge clk) if (scan_valid) lines[{row[0], got}] <= scan_q;
    always @(posedge clk) q <= lines[{odd, sx[8:2]}];

    // The line buffer answers a clock after the address, so everything else is a clock late too.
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
            sel_d     <= sx[1:0];
        end
    assign vid_pixel = pic_d ? q[8 * sel_d +: 8] : back;
endmodule

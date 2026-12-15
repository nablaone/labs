`default_nettype none
`timescale 1ns/1ps

// Video: 320x200 pixels, 1 bit each, shown on a 640x480 VGA screen (every
// pixel doubled in both directions, 40 black lines above and below).
//
// The picture is in ordinary RAM. The video unit fetches it over the bus by
// DMA, as a second Wishbone master - the CPU is not involved. So this module
// has two Wishbone ports:
//
//   slave  (registers at $D400, the CPU programs it)
//     0  CTRL    bit 0: enable
//     1  BASE_L  \ address of the picture in RAM, 8000 bytes,
//     2  BASE_H  /   40 bytes a row, bit 7 = leftmost pixel
//     3  STATUS  bit 7: in vertical blank; bit 0: underrun (sticky, write 1 to clear)
//     4  FRAME   frame counter, +1 at the start of every vertical blank
//
//   master (DMA): reads one picture row - 40 bytes - as one Wishbone block
//     cycle: CYC held for all 40 transfers, so the arbiter does not switch in
//     between. 40 bytes x 2 clocks = 80 clocks, while a row lasts 2 lines x
//     800 clocks: the video takes about 5 % of the bus.
//
// VGA 640x480 at 60 Hz, pixel clock 25.175 MHz (= the system clock here):
//
//            visible  front porch  sync  back porch  total
//   pixels     640        16        96       48        800    (one line: 31.8 us)
//   lines      480        10         2       33        525    (one frame: 16.7 ms)
//   hsync and vsync are active low.
//
// Line buffer, two halves (ping-pong): while picture row r is shown from one
// half - on two screen lines - row r+1 is fetched into the other.
//
//   screen line   38     39  |  40     41  |  42     43  |  44 ...
//   shown         -      -   |  row 0      |  row 1      |  row 2
//   fetched       row 0      |  row 1      |  row 2      |  row 3
//
// If a fetch is not finished when its row is due (the bus was busy for 1600
// clocks), the STATUS underrun bit is set - the picture would be wrong.
module wb_video (
    input  wire        clk,
    input  wire        rst,
    // slave: registers
    input  wire        wbs_stb_i,
    input  wire        wbs_we_i,
    input  wire [2:0]  wbs_adr_i,
    input  wire [7:0]  wbs_dat_i,
    output reg  [7:0]  wbs_dat_o,
    output reg         wbs_ack_o,
    // master: DMA
    output reg         wbm_cyc_o,
    output wire        wbm_stb_o,
    output wire        wbm_we_o,
    output reg  [15:0] wbm_adr_o,
    input  wire [7:0]  wbm_dat_i,
    input  wire        wbm_ack_i,
    // VGA
    output reg         vga_hsync,
    output reg         vga_vsync,
    output reg         vga_pixel
);
    // ---- registers ------------------------------------------------------------
    reg        enable, underrun;
    reg [15:0] base;
    reg [7:0]  frame;

    // ---- beam position ---------------------------------------------------------
    reg [9:0] h, v;                                  // 0..799, 0..524
    wire line_end  = (h == 10'd799);
    always @(posedge clk)
        if (rst) begin h <= 10'd0; v <= 10'd0; end
        else if (line_end) begin
            h <= 10'd0;
            v <= (v == 10'd524) ? 10'd0 : v + 10'd1;
        end else h <= h + 10'd1;

    wire vblank = (v >= 10'd480);

    // ---- DMA: fetch picture row r on screen line 38 + 2r ------------------------
    // `running` follows `enable`, but only changes at the top of the picture
    // (line 38, where row 0 is fetched): switched on in the middle of a frame,
    // the DMA would start without an address, and the screen would show half
    // a picture. So the picture starts with the next whole frame.
    reg        running;
    always @(posedge clk)
        if (rst)                         running <= 1'b0;
        else if (h == 10'd0 && v == 10'd38) running <= enable;

    wire [9:0] fv        = v - 10'd38;                // fetch line, counted from 38
    wire       first_row = (v == 10'd38);
    wire       on        = first_row ? enable : running;   // at line 38 `running` is only being set
    wire       fetch_now = on && h == 10'd0 && v >= 10'd38 && v <= 10'd436 && !fv[0];
    wire       fetch_buf = fv[1];                    // row r = fv/2; its half = r & 1

    reg [7:0] linebuf [0:79];                        // half 0: 0..39, half 1: 40..79
    reg [5:0] cnt;                                   // bytes fetched in this row
    reg       half;                                  // the half being filled

    assign wbm_stb_o = wbm_cyc_o;
    assign wbm_we_o  = 1'b0;                         // the video only reads

    always @(posedge clk) begin
        if (rst) wbm_cyc_o <= 1'b0;
        else if (fetch_now) begin
            if (wbm_cyc_o) underrun <= 1'b1;         // the previous row is still not here
            wbm_cyc_o <= 1'b1;
            cnt       <= 6'd0;
            half      <= fetch_buf;
            if (first_row) wbm_adr_o <= base;        // rows follow each other in RAM
        end else if (wbm_cyc_o && wbm_ack_i) begin
            linebuf[(half ? 7'd40 : 7'd0) + {1'b0, cnt}] <= wbm_dat_i;
            wbm_adr_o <= wbm_adr_o + 16'd1;
            cnt       <= cnt + 6'd1;
            if (cnt == 6'd39) wbm_cyc_o <= 1'b0;     // end of the block cycle
        end

        // the register side shares `underrun`: written here too
        if (rst) underrun <= 1'b0;
        else if (wbs_stb_i && !wbs_ack_o && wbs_we_i && wbs_adr_i == 3'd3 && wbs_dat_i[0])
            underrun <= 1'b0;
    end

    // ---- pixels: picture row (v - 40) / 2, column h / 2 ---------------------------
    wire [9:0] sv      = v - 10'd40;
    wire       shown   = running && h < 10'd640 && v >= 10'd40 && v < 10'd440;
    wire [6:0] byte_ix = (sv[1] ? 7'd40 : 7'd0) + {1'b0, h[9:4]};   // h / 16: 8 pixels x 2
    wire [7:0] cur     = linebuf[byte_ix];
    wire       bit_on  = cur[3'd7 - h[3:1]];

    wire unused = &{1'b0, fv[9:2], sv[9:2], sv[0]};   // only the row parity is needed

    // registered, so all three outputs change together
    always @(posedge clk) begin
        vga_hsync <= !(h >= 10'd656 && h < 10'd752);
        vga_vsync <= !(v >= 10'd490 && v < 10'd492);
        vga_pixel <= shown && bit_on;
    end

    // ---- register access (Wishbone slave) -----------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            enable <= 1'b0; base <= 16'h0000; frame <= 8'd0; wbs_ack_o <= 1'b0;
        end else begin
            wbs_ack_o <= wbs_stb_i & ~wbs_ack_o;
            if (h == 10'd0 && v == 10'd480) frame <= frame + 8'd1;
            if (wbs_stb_i && !wbs_ack_o) begin
                if (wbs_we_i)
                    case (wbs_adr_i)
                        3'd0: enable    <= wbs_dat_i[0];
                        3'd1: base[7:0] <= wbs_dat_i;
                        3'd2: base[15:8] <= wbs_dat_i;
                        default: ;
                    endcase
                case (wbs_adr_i)
                    3'd0:    wbs_dat_o <= {7'd0, enable};
                    3'd1:    wbs_dat_o <= base[7:0];
                    3'd2:    wbs_dat_o <= base[15:8];
                    3'd3:    wbs_dat_o <= {vblank, 6'd0, underrun};
                    3'd4:    wbs_dat_o <= frame;
                    default: wbs_dat_o <= 8'h00;
                endcase
            end
        end
    end
endmodule

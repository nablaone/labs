`default_nettype none
`timescale 1ns/1ps

// Picture signals -> the HDMI connector (plain DVI: picture only, no sound).
//
// Three channels (blue, green, red) and a clock. Every pixel clock each
// channel sends a 10-bit TMDS word, 252 Mbit/s, so 10 bits have to leave in
// one 25.2 MHz period. No logic runs at that speed: OSER10, a shift register
// inside the FPGA's I/O block, does it, sending a bit on both edges of the
// 126 MHz clock (5 x 2 = 10). TLVDS_OBUF drives a pair of pins with the signal
// and its opposite.
module hdmi_out (
    input  wire        clk,            // pixel clock, 25.2 MHz
    input  wire        clk_x5,         // 126 MHz
    input  wire        rst,
    input  wire        hsync,
    input  wire        vsync,
    input  wire        de,
    input  wire [23:0] rgb,
    output wire        tmds_clk_p,
    output wire        tmds_clk_n,
    output wire [2:0]  tmds_d_p,       // 0 blue, 1 green, 2 red
    output wire [2:0]  tmds_d_n
);
    wire [9:0] word [0:3];
    tmds_encoder u_blue  (.clk(clk), .rst(rst), .de(de), .d(rgb[7:0]),   .c({vsync, hsync}), .q(word[0]));
    tmds_encoder u_green (.clk(clk), .rst(rst), .de(de), .d(rgb[15:8]),  .c(2'b00),          .q(word[1]));
    tmds_encoder u_red   (.clk(clk), .rst(rst), .de(de), .d(rgb[23:16]), .c(2'b00),          .q(word[2]));
    // The clock goes through a serializer too, so it is delayed like the data.
    assign word[3] = 10'b0000011111;

    wire [3:0] ser, p, n;
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : lane
            OSER10 u_ser (.PCLK(clk), .FCLK(clk_x5), .RESET(rst), .Q(ser[i]),
                          .D0(word[i][0]), .D1(word[i][1]), .D2(word[i][2]), .D3(word[i][3]),
                          .D4(word[i][4]), .D5(word[i][5]), .D6(word[i][6]), .D7(word[i][7]),
                          .D8(word[i][8]), .D9(word[i][9]));
            TLVDS_OBUF u_buf (.I(ser[i]), .O(p[i]), .OB(n[i]));
        end
    endgenerate
    assign {tmds_clk_p, tmds_d_p} = p;
    assign {tmds_clk_n, tmds_d_n} = n;
endmodule

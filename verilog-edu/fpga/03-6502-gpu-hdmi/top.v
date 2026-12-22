`default_nettype none
`timescale 1ns/1ps

// The dual 6502 + GPU system on the Tang Nano 20K, with HDMI.
// Everything runs at the 25.2 MHz pixel clock, so there is one clock domain.
//   S1    resets the CPUs, the UART and the drawing; the picture signal goes on
//   LED0  blinks: the PLL and the clock run      LED1  reset
//   LED2  core 0 has written to the UART         LED3  core 1 runs
module top (
    input  wire       clk,             // 27 MHz
    input  wire       s1,              // HIGH while pressed
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire [5:0] led,
    output wire       tmds_clk_p,
    output wire       tmds_clk_n,
    output wire [2:0] tmds_d_p,
    output wire [2:0] tmds_d_n
);
    localparam [23:0] INK = 24'hFFFFFF, PAPER = 24'h000060;    // white on dark blue

    wire pclk, clk_x5, locked;
    clocks u_clocks (.clk_27(clk), .clk_x5(clk_x5), .clk(pclk), .locked(locked));

    // Power-on reset. pclk stands still until the PLL has locked, so this
    // counter starts only then.
    /* verilator lint_off PROCASSINIT */
    reg [15:0] por     = 16'd0;
    reg [1:0]  s1_sync = 2'b00;
    reg [24:0] blink   = 25'd0;
    /* verilator lint_on PROCASSINIT */
    always @(posedge pclk) begin
        if (!por[15]) por <= por + 16'd1;
        s1_sync <= {s1_sync[0], s1};
        blink   <= blink + 25'd1;
    end
    wire por_rst = ~por[15];
    reg  rst;
    initial rst = 1'b1;
    always @(posedge pclk) rst <= por_rst | s1_sync[1];

    wire hsync, vsync, de, pixel, uart_wr, core1_run;
    soc_gpu u_soc (.clk(pclk), .rst(rst), .vid_rst(por_rst), .uart_tx(uart_tx), .uart_rx(uart_rx),
                   .vid_hsync(hsync), .vid_vsync(vsync), .vid_de(de), .vid_pixel(pixel),
                   .uart_wr(uart_wr), .core1_run(core1_run));

    hdmi_out u_hdmi (.clk(pclk), .clk_x5(clk_x5), .rst(por_rst),
                     .hsync(hsync), .vsync(vsync), .de(de), .rgb(pixel ? INK : PAPER),
                     .tmds_clk_p(tmds_clk_p), .tmds_clk_n(tmds_clk_n),
                     .tmds_d_p(tmds_d_p), .tmds_d_n(tmds_d_n));

    reg started;
    always @(posedge pclk)
        if (rst) started <= 1'b0;
        else if (uart_wr) started <= 1'b1;

    wire unused = &{1'b0, locked};     // it holds the clock divider, inside clocks.v

    assign led = ~{2'b00, core1_run, started, rst, blink[24]};  // the LEDs light on a low pin
endmodule

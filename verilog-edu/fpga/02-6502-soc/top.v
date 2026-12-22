`default_nettype none
`timescale 1ns/1ps

// The 6502 SoC on the Tang Nano 20K: 14's SoC (with a ROM for the firmware),
// clocked straight from the 27 MHz oscillator.
//  - reset: at power-on (bitstream load), and while button S1 is held;
//  - UART to the PC through the BL616 (112500 baud, set by the firmware);
//  - LED0 blinks (the clock runs), LED1 is lit during reset,
//    LED2 lights once the CPU has written to the UART (the firmware started).
module top (
    input  wire       clk,
    input  wire       s1,              // HIGH while pressed
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire [5:0] led
);
    // Power-on reset, as in 01: flip-flops start at their initial value.
    // These registers run before (or without) reset, so they need one.
    /* verilator lint_off PROCASSINIT */
    reg [15:0] por     = 16'd0;
    reg [1:0]  s1_sync = 2'b00;
    reg [24:0] blink   = 25'd0;        // bit 24 toggles every 0.62 s
    /* verilator lint_on PROCASSINIT */
    always @(posedge clk) if (!por[15]) por <= por + 16'd1;

    // S1 comes from outside the clock domain: two flip-flops before use.
    always @(posedge clk) s1_sync <= {s1_sync[0], s1};

    wire rst = ~por[15] | s1_sync[1];

    wire [7:0] vid_dat;
    wire       uart_wr;
    soc_fpga u_soc (.clk(clk), .rst(rst), .uart_tx(uart_tx), .uart_rx(uart_rx),
                    .uart_wr(uart_wr), .vid_adr(13'd0), .vid_dat(vid_dat));   // no display yet

    // Status LEDs.
    always @(posedge clk) blink <= blink + 25'd1;

    reg started;                       // reset is high from power-on
    always @(posedge clk)
        if (rst) started <= 1'b0;
        else if (uart_wr) started <= 1'b1;

    wire [5:0] on = {3'b000, started, rst, blink[24]};
    assign led = ~on;                  // the LEDs light on a low pin

    wire unused = &{1'b0, vid_dat};
endmodule

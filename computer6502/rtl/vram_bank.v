`default_nettype none
`timescale 1ns/1ps

// One bank of video RAM: one bit per word (one pixel). As in 21, but a write
// can also clear a pixel: a character with a background needs that.
//   port A: read, for the scan-out (data the clock after the address)
//   port B: write, for the drawing engines
// 16000 x 1 bit is one Gowin block RAM (16K x 1).
module vram_bank (
    input  wire        clk,
    input  wire [13:0] a_addr,
    output reg         a_q,
    input  wire        b_we,
    input  wire [13:0] b_addr,
    input  wire        b_d
);
    reg mem [0:16383];
`ifndef SYNTHESIS                      // on the chip, block RAM without contents starts at 0
    integer i;
    initial for (i = 0; i < 16384; i = i + 1) mem[i] = 1'b0;
`endif

    always @(posedge clk) a_q <= mem[a_addr];
    always @(posedge clk) if (b_we) mem[b_addr] <= b_d;
endmodule

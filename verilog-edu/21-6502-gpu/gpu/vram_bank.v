`default_nettype none
`timescale 1ns/1ps

// One bank of video RAM: one bit per word (one pixel), two ports - like an
// FPGA block RAM configured 1 bit wide, true dual-port:
//   port A: read, for the scan-out (registered: data the clock after the address)
//   port B: write a 1, for the line engines
// The drawing only ever sets pixels, so a write needs no read first.
module vram_bank #(
    parameter DEPTH = 16000,
    parameter AW    = 14
) (
    input  wire          clk,
    input  wire [AW-1:0] a_addr,
    output reg           a_q,
    input  wire          b_we,
    input  wire [AW-1:0] b_addr
);
    reg mem [0:DEPTH-1];
    integer i;
    initial for (i = 0; i < DEPTH; i = i + 1) mem[i] = 1'b0;   // the screen starts black

    always @(posedge clk) begin
        a_q <= mem[a_addr];
        if (b_we) mem[b_addr] <= 1'b1;
    end
endmodule

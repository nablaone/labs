`default_nettype none
`timescale 1ns/1ps

// 32 flip-flops + an adder feeding back: essentially RISC-V's mtime.
module counter (
    input  wire        clk,
    input  wire        rst,
    output reg  [31:0] count
);
    always @(posedge clk)
        if (rst) count <= 32'd0;
        else     count <= count + 32'd1;
endmodule

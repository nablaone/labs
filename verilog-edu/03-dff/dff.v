`default_nettype none
`timescale 1ns/1ps

// D flip-flop with synchronous reset and enable.
module dff (
    input  wire clk,        // clock
    input  wire rst,        // synchronous reset, active high
    input  wire en,         // enable: only load d when en = 1
    input  wire d,          // data in
    output reg  q           // data out
);
    always @(posedge clk)
        if (rst)     q <= 1'b0;
        else if (en) q <= d;    // when en = 0, q keeps its value
endmodule

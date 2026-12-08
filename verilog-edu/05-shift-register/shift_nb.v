`default_nettype none
`timescale 1ns/1ps

// The most important Verilog rule: use <= (non-blocking) in clocked blocks.
//
// shift_nb: both flip-flops sample their inputs at the same clock edge, like
//           real hardware -> a 2-stage shift register (c = a delayed 2 clocks).
// See shift_bl.v for the same circuit written wrong, with = (blocking).
module shift_nb (
    input  wire clk,
    input  wire a,
    output reg  b,
    output reg  c
);
    always @(posedge clk) begin
        b <= a;
        c <= b;
    end
endmodule

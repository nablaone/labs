`default_nettype none
`timescale 1ns/1ps

// The most important Verilog rule: use <= (non-blocking) in clocked blocks.
//
// shift_nb: both flip-flops sample their inputs at the same clock edge, like
//           real hardware -> a 2-stage shift register (c = a delayed 2 clocks).
// shift_bl: written with = (blocking). b is updated first, then c reads the
//           NEW b -> the circuit silently becomes 1 stage (c = a delayed 1 clock).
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

module shift_bl (
    input  wire clk,
    input  wire a,
    output reg  b,
    output reg  c
);
    always @(posedge clk) begin
        b = a;      // WRONG for sequential logic - shown here on purpose
        c = b;
    end
endmodule

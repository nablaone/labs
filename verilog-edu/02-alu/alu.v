`default_nettype none
`timescale 1ns/1ps

// Combinational block: an always @(*) that assigns y on EVERY path.
// "reg" is only Verilog syntax for "assigned inside always" - no flip-flop here.
module alu (
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [1:0] op,
    output reg  [7:0] y
);
    always @(*)
        case (op)
            2'b00:   y = a + b;     // adder
            2'b01:   y = a - b;     // subtractor
            2'b10:   y = a & b;     // bitwise AND
            default: y = a | b;     // bitwise OR (default avoids a latch)
        endcase
endmodule

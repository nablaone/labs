`default_nettype none
`timescale 1ns/1ps

// Exercise 31: an 8-bit ALU (arithmetic logic unit).
//
//   op  operation    y          carry
//   0   ADD          a + b      1 when the sum doesn't fit in 8 bits (carry out)
//   1   SUB          a - b      1 when a >= b ("no borrow", as on the 6502 and ARM)
//   2   AND          a & b      0
//   3   OR           a | b      0
//
//   zero: 1 when y is 0, for every operation
//
// Here + and - are allowed: this exercise is about putting operations
// together, not about building the adder again.
module alu (
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [1:0] op,
    output reg  [7:0] y,
    output reg        carry,
    output wire       zero
);
    // ---- TODO: your code starts here ----
    always @(*) begin
        y     = 8'd0;
        carry = 1'b0;
    end
    assign zero = 1'b0;
    // ---- your code ends here ----
endmodule

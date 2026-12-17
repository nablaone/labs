`default_nettype none
`timescale 1ns/1ps

// Exercise 28: a full adder.
//
// Adds three bits - a, b and a carry coming in - and gives a 2-bit result:
// sum is the low bit, cout (carry out) the high bit.
//   a + b + cin = 0 -> cout sum = 0 0
//               = 1 ->            0 1
//               = 2 ->            1 0
//               = 3 ->            1 1
//
// Use gates only (& | ^ ~), no +. Two assign lines.
module full_adder (
    input  wire a,
    input  wire b,
    input  wire cin,
    output wire sum,
    output wire cout
);
    // ---- TODO: your code starts here ----
    assign sum  = 1'b0;
    assign cout = 1'b0;
    // ---- your code ends here ----
endmodule

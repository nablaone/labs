`default_nettype none
`timescale 1ns/1ps

// Exercise 22: logic gates.
//
// Five gates, each one line. Use only the bitwise operators:
//   &  AND      |  OR      ^  XOR      ~  NOT
// and parentheses.
module gates (
    input  wire a,
    input  wire b,
    output wire y_and,          // 1 when a and b are both 1
    output wire y_or,           // 1 when a or b (or both) is 1
    output wire y_xor,          // 1 when exactly one of them is 1
    output wire y_nand,         // the opposite of AND
    output wire y_not           // the opposite of a
);
    // ---- TODO: your code starts here ----
    assign y_and  = 1'b0;
    assign y_or   = 1'b0;
    assign y_xor  = 1'b0;
    assign y_nand = 1'b0;
    assign y_not  = 1'b0;
    // ---- your code ends here ----
endmodule

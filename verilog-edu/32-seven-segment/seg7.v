`default_nettype none
`timescale 1ns/1ps

// Exercise 32: a seven-segment display decoder.
//
// hex (0-15) in, the seven segments out, 1 = lit. The segments are named
// a to g, and seg[0] is a, seg[1] is b, ... seg[6] is g:
//
//        a
//       ---
//    f |   | b
//       -g-
//    e |   | c
//       ---
//        d
//
// Digits 0-9, then A b C d E F (b and d lower case, so they don't look like
// 8 and 0). The test prints every digit as it should look; see the README.
module seg7 (
    input  wire [3:0] hex,
    output reg  [6:0] seg              // {g, f, e, d, c, b, a}
);
    always @(*) begin
        // ---- TODO: your code starts here ----
        seg = 7'b0000000;
        // ---- your code ends here ----
    end
endmodule

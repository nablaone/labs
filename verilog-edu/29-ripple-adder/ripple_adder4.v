`default_nettype none
`timescale 1ns/1ps

// Exercise 29: a 4-bit adder built from four full adders.
//
//        a[3] b[3]       a[2] b[2]       a[1] b[1]       a[0] b[0]
//          |   |           |   |           |   |           |   |
//        +-------+  c3   +-------+  c2   +-------+  c1   +-------+
//  cout <|  fa3  |<------|  fa2  |<------|  fa1  |<------|  fa0  |<- cin
//        +-------+       +-------+       +-------+       +-------+
//            |               |               |               |
//          sum[3]          sum[2]          sum[1]          sum[0]
//
// Each full adder takes one column: its bits of a and b, and the carry from
// the column to its right. Instantiate full_adder (full_adder.v) four times
// and connect them as drawn. The carries between them are the wires c1-c3.
// No +: the adding is done by the four full adders.
module ripple_adder4 (
    input  wire [3:0] a,
    input  wire [3:0] b,
    input  wire       cin,
    output wire [3:0] sum,
    output wire       cout
);
    wire c1, c2, c3;                    // the carries between the columns

    // ---- TODO: your code starts here ----
    // replace these two lines with four full_adder instances
    assign sum  = 4'd0;
    assign cout = 1'b0;
    // ---- your code ends here ----
endmodule

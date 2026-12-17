`default_nettype none
`timescale 1ns/1ps

// Exercise 26: a 2-to-4 decoder with enable.
//
// Exactly one output bit is 1 - the one numbered by in - while en is 1:
//   en=1, in=0 -> y = 0001     en=1, in=2 -> y = 0100
//   en=1, in=1 -> y = 0010     en=1, in=3 -> y = 1000
//   en=0       -> y = 0000, whatever in is
//
// Write it with an if and a case. Make sure y gets a value on EVERY path
// through the block (see the README: otherwise you build a latch).
module decoder (
    input  wire [1:0] in,
    input  wire       en,
    output reg  [3:0] y
);
    always @(*) begin
        // ---- TODO: your code starts here ----
        y = 4'b0000;
        // ---- your code ends here ----
    end
endmodule

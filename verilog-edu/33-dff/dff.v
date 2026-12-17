`default_nettype none
`timescale 1ns/1ps

// Exercise 33: a D flip-flop.
//
// On every rising edge of clk, q takes the value d has at that moment, and
// holds it until the next rising edge - whatever d does in between.
//
//   clk   _/‾\_/‾\_/‾\_/‾\_
//   d     ‾‾‾\___/‾‾‾‾‾\___
//   q     ???‾‾‾‾\___/‾‾‾‾‾\_     (changes only at rising edges)
//
// One line inside the always block, with <= (non-blocking assignment).
module dff (
    input  wire clk,
    input  wire d,
    output reg  q
);
    always @(posedge clk) begin
        // ---- TODO: your code starts here ----
        q <= 1'b0;
        // ---- your code ends here ----
    end
endmodule

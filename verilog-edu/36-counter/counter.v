`default_nettype none
`timescale 1ns/1ps

// Exercise 36: a modulo-MAX counter.
//
// count goes 0, 1, 2, ... MAX-1, 0, 1, ... - one step at each rising edge
// where en is 1; it holds when en is 0. rst (synchronous) sets it to 0.
//
// wrap is combinational: 1 in a clock cycle where the next edge will take
// count from MAX-1 back to 0 - that is, while count == MAX-1 and en is 1.
// (It's the carry out of this counter: chain it into the en of another
// counter and you get a two-digit counter.)
module counter #(
    parameter MAX = 10                 // 2 .. 256
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       en,
    output reg  [7:0] count,
    output wire       wrap
);
    // ---- TODO: your code starts here ----
    always @(posedge clk) begin
        count <= 8'd0;
    end
    assign wrap = 1'b0;
    // ---- your code ends here ----
endmodule

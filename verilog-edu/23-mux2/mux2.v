`default_nettype none
`timescale 1ns/1ps

// Exercise 23: a 2:1 multiplexer.
//
// The output is a copy of a when sel is 0, and a copy of b when sel is 1.
// One assign, with the conditional operator:  condition ? if_true : if_false
module mux2 (
    input  wire a,
    input  wire b,
    input  wire sel,
    output wire y
);
    // ---- TODO: your code starts here ----
    assign y = 1'b0;
    // ---- your code ends here ----
endmodule

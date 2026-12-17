`default_nettype none
`timescale 1ns/1ps

// A full adder (exercise 28), given here finished: a + b + cin -> {cout, sum}.
// Written with + so it doesn't give away 28's gate version; the circuit is
// the same. You don't need to change this file.
module full_adder (
    input  wire a,
    input  wire b,
    input  wire cin,
    output wire sum,
    output wire cout
);
    assign {cout, sum} = a + b + cin;
endmodule

`default_nettype none
`timescale 1ns/1ps

// Exercise 30: an N-bit ripple-carry adder, any width, with generate.
//
// The same chain as exercise 29, but N full adders, made by a generate loop.
// The carries are one bus, c[0..N]: c[i] goes into column i, c[i+1] comes out.
//
//   c[N] <- [ fa N-1 ] <- c[N-1] ... c[2] <- [ fa 1 ] <- c[1] <- [ fa 0 ] <- c[0]
//
// c[0] and c[N] are already connected to cin and cout below.
module adder_n #(
    parameter N = 8
) (
    input  wire [N-1:0] a,
    input  wire [N-1:0] b,
    input  wire         cin,
    output wire [N-1:0] sum,
    output wire         cout
);
    wire [N:0] c;                       // the carry chain
    assign c[0] = cin;
    assign cout = c[N];

    // ---- TODO: your code starts here ----
    // replace this line with a generate loop of full_adder instances
    assign sum = {N{1'b0}};
    // ---- your code ends here ----
endmodule

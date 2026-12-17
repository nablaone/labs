`default_nettype none
`timescale 1ns/1ps

// Exercise 25: a 4:1 multiplexer, 8 bits wide, with case.
//
// sel = 0 -> y = a,  sel = 1 -> y = b,  sel = 2 -> y = c,  sel = 3 -> y = d
//
// y is declared "reg" because it is assigned inside an always block. That
// doesn't make it a register: always @(*) describes combinational logic.
module mux4 (
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [7:0] c,
    input  wire [7:0] d,
    input  wire [1:0] sel,
    output reg  [7:0] y
);
    always @(*) begin
        // ---- TODO: your code starts here ----
        y = 8'd0;
        // ---- your code ends here ----
    end
endmodule

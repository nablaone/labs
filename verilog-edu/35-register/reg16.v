`default_nettype none
`timescale 1ns/1ps

// Exercise 35: a 16-bit register with byte enables.
//
// Two write strobes, one per byte - like the byte enables of a 16- or 32-bit
// bus, which let the CPU write a single byte of a wider word:
//   we[0] = 1 -> the low byte  q[7:0]  takes d[7:0]
//   we[1] = 1 -> the high byte q[15:8] takes d[15:8]
//   both      -> the whole word
//   neither   -> q holds
// rst (synchronous) clears all 16 bits and wins over we.
module reg16 (
    input  wire        clk,
    input  wire        rst,
    input  wire [1:0]  we,
    input  wire [15:0] d,
    output reg  [15:0] q
);
    always @(posedge clk) begin
        // ---- TODO: your code starts here ----
        q <= 16'd0;
        // ---- your code ends here ----
    end
endmodule

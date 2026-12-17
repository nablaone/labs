`default_nettype none
`timescale 1ns/1ps

// Exercise 34: a D flip-flop with synchronous reset and enable.
//
// At each rising edge of clk:
//   rst = 1           -> q becomes 0           (reset wins over everything)
//   rst = 0, en = 1   -> q becomes d           (load)
//   rst = 0, en = 0   -> q stays as it is      (hold)
// Between edges nothing happens - not even when rst goes high
// ("synchronous" reset: it acts only at a clock edge).
module dffre (
    input  wire clk,
    input  wire rst,
    input  wire en,
    input  wire d,
    output reg  q
);
    always @(posedge clk) begin
        // ---- TODO: your code starts here ----
        q <= 1'b0;
        // ---- your code ends here ----
    end
endmodule

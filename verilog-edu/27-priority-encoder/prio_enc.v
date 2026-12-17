`default_nettype none
`timescale 1ns/1ps

// Exercise 27: a priority encoder.
//
// Eight request lines. idx is the NUMBER of the highest request that is 1,
// and valid says whether any request is 1 at all:
//   req = 0000_0000 -> valid = 0, idx = 0
//   req = 0000_0100 -> valid = 1, idx = 2
//   req = 0010_0110 -> valid = 1, idx = 5     (bits 5, 2, 1 are set: 5 wins)
//   req = 1000_0001 -> valid = 1, idx = 7
//
// Write it inside the always block, with a for loop or with casez
// (see the README).
module prio_enc (
    input  wire [7:0] req,
    output reg  [2:0] idx,
    output reg        valid
);
    integer i;                          // for a loop, if you use one

    always @(*) begin
        // ---- TODO: your code starts here ----
        idx   = 3'd0;
        valid = 1'b0;
        // ---- your code ends here ----
    end
endmodule

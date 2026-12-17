`default_nettype none
`timescale 1ns/1ps

// Exercise 24: vectors (buses).
//
// x is an 8-bit bus: x[7] is the leftmost (most significant) bit, x[0] the
// rightmost. Five outputs, each one line:
//
//   hi        the upper four bits of x                    x = 1011_0010 -> 1011
//   swapped   the two halves (nibbles) exchanged          x = 1011_0010 -> 0010_1011
//   reversed  the bits in the opposite order              x = 1011_0010 -> 0100_1101
//   sext      x as a signed number, widened to 16 bits:   x = 1011_0010 -> 1111_1111_1011_0010
//             the top 8 bits are copies of x[7]           x = 0011_0010 -> 0000_0000_0011_0010
//   parity    1 when an odd number of x's bits are 1      x = 1011_0010 -> 0 (four 1s)
module vectors (
    input  wire [7:0]  x,
    output wire [3:0]  hi,
    output wire [7:0]  swapped,
    output wire [7:0]  reversed,
    output wire [15:0] sext,
    output wire        parity
);
    // ---- TODO: your code starts here ----
    assign hi       = 4'd0;
    assign swapped  = 8'd0;
    assign reversed = 8'd0;
    assign sext     = 16'd0;
    assign parity   = 1'b0;
    // ---- your code ends here ----
endmodule

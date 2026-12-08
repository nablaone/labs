`default_nettype none
`timescale 1ns/1ps

// shift_bl: shift_nb.v written with = (blocking). b is updated first, then c
//           reads the NEW b -> the circuit silently becomes 1 stage
//           (c = a delayed 1 clock).
//
// WRONG for sequential logic - shown here on purpose. Simulation runs without
// complaint; only the testbench or a linter notices: `make lint-wrong` shows
// the linter flagging it (BLKSEQ).
// (Comments must not start with the word "verilator": the linter reads those
// as directives to itself.)
module shift_bl (
    input  wire clk,
    input  wire a,
    output reg  b,
    output reg  c
);
    always @(posedge clk) begin
        b = a;
        c = b;
    end
endmodule

`default_nettype none
`timescale 1ns/1ps

// Test for exercise 24: all 256 values of x, every output.
// The expected values are computed bit by bit, the long way.
// Don't edit this file.
module tb;
    reg  [7:0]  x;
    wire [3:0]  hi;
    wire [7:0]  swapped, reversed;
    wire [15:0] sext;
    wire        parity;

    vectors dut (.x(x), .hi(hi), .swapped(swapped), .reversed(reversed),
                 .sext(sext), .parity(parity));

    integer checks = 0, fails = 0, i, k;
    reg [3:0]  e_hi;
    reg [7:0]  e_swapped, e_reversed;
    reg [15:0] e_sext;
    reg        e_parity;

    task check(input [8*8-1:0] name, input [15:0] got, input [15:0] expected, input integer width);
        begin
            checks = checks + 1;
            if (got !== expected) begin
                fails = fails + 1;
                if (fails <= 10) begin
                    if (width == 16)
                        $display("FAIL: x=%b -> %0s expected %b, got %b", x, name, expected, got);
                    else if (width == 8)
                        $display("FAIL: x=%b -> %0s expected %b, got %b", x, name, expected[7:0], got[7:0]);
                    else if (width == 4)
                        $display("FAIL: x=%b -> %0s expected %b, got %b", x, name, expected[3:0], got[3:0]);
                    else
                        $display("FAIL: x=%b -> %0s expected %b, got %b", x, name, expected[0], got[0]);
                end
            end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 256; i = i + 1) begin
            x = i[7:0];
            #10;
            e_parity = 1'b0;
            for (k = 0; k < 8; k = k + 1) begin
                e_reversed[k] = x[7 - k];
                e_parity      = e_parity ^ x[k];
            end
            for (k = 0; k < 4; k = k + 1) begin
                e_hi[k]          = x[k + 4];
                e_swapped[k]     = x[k + 4];
                e_swapped[k + 4] = x[k];
            end
            for (k = 0; k < 16; k = k + 1) e_sext[k] = (k < 8) ? x[k] : x[7];
            check("hi",       {12'd0, hi},      {12'd0, e_hi},      4);
            check("swapped",  {8'd0, swapped},  {8'd0, e_swapped},  8);
            check("reversed", {8'd0, reversed}, {8'd0, e_reversed}, 8);
            check("sext",     sext,             e_sext,             16);
            check("parity",   {15'd0, parity},  {15'd0, e_parity},  1);
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

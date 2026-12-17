`default_nettype none
`timescale 1ns/1ps

// Test for exercise 23: all 8 combinations of a, b and sel.
// Don't edit this file.
module tb;
    reg  a, b, sel;
    wire y;

    mux2 dut (.a(a), .b(b), .sel(sel), .y(y));

    integer checks = 0, fails = 0, i;
    reg expected;

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 8; i = i + 1) begin
            {sel, a, b} = i[2:0];
            #10;
            expected = sel ? b : a;
            checks = checks + 1;
            if (y !== expected) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: sel=%b a=%b b=%b -> y expected %b (= %s), got %b",
                             sel, a, b, expected, sel ? "b" : "a", y);
            end
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

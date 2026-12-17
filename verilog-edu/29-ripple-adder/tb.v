`default_nettype none
`timescale 1ns/1ps

// Test for exercise 29: all 512 combinations of a, b and cin.
// Don't edit this file.
module tb;
    reg  [3:0] a, b;
    reg        cin;
    wire [3:0] sum;
    wire       cout;

    ripple_adder4 dut (.a(a), .b(b), .cin(cin), .sum(sum), .cout(cout));

    integer checks = 0, fails = 0, i, total;

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 512; i = i + 1) begin
            {cin, a, b} = i[8:0];
            #10;
            total = a + b + cin;                    // 0..31
            checks = checks + 1;
            if ({cout, sum} !== total[4:0]) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: %0d + %0d + cin %b = %0d -> expected cout=%b sum=%b, got cout=%b sum=%b",
                             a, b, cin, total, total[4], total[3:0], cout, sum);
            end
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

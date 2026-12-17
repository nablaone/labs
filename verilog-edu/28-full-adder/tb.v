`default_nettype none
`timescale 1ns/1ps

// Test for exercise 28: all 8 combinations of a, b, cin.
// Don't edit this file.
module tb;
    reg  a, b, cin;
    wire sum, cout;

    full_adder dut (.a(a), .b(b), .cin(cin), .sum(sum), .cout(cout));

    integer checks = 0, fails = 0, i, total;

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 8; i = i + 1) begin
            {a, b, cin} = i[2:0];
            #10;
            total = a + b + cin;                    // 0..3
            checks = checks + 1;
            if ({cout, sum} !== total[1:0]) begin
                fails = fails + 1;
                $display("FAIL: a=%b b=%b cin=%b (sum of %0d) -> expected cout=%b sum=%b, got cout=%b sum=%b",
                         a, b, cin, total, total[1], total[0], cout, sum);
            end
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

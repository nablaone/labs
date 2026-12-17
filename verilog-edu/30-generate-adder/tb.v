`default_nettype none
`timescale 1ns/1ps

// Test for exercise 30: the same adder built three times, at three widths:
//   N = 3   every combination (128)
//   N = 8   the default width: 2000 random cases
//   N = 16  2000 random cases
// Don't edit this file.
module tb;
    reg  [2:0]  a3, b3;
    reg  [7:0]  a8, b8;
    reg  [15:0] a16, b16;
    reg         cin;
    wire [2:0]  s3;
    wire [7:0]  s8;
    wire [15:0] s16;
    wire        c3, c8, c16;

    adder_n #(.N(3))  dut3  (.a(a3),  .b(b3),  .cin(cin), .sum(s3),  .cout(c3));
    adder_n           dut8  (.a(a8),  .b(b8),  .cin(cin), .sum(s8),  .cout(c8));     // default N
    adder_n #(.N(16)) dut16 (.a(a16), .b(b16), .cin(cin), .sum(s16), .cout(c16));

    integer checks = 0, fails = 0, i;
    integer seed = 30;
    reg [16:0] total;

    task check(input integer n, input [16:0] got);
        begin
            checks = checks + 1;
            if (got !== total) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: N=%0d: %0d + %0d + cin %b -> expected %0d, got %0d (cout:sum = %b)",
                             n, n == 3 ? a3 : n == 8 ? a8 : a16, n == 3 ? b3 : n == 8 ? b8 : b16,
                             cin, total, got, got);
            end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 128; i = i + 1) begin
            {cin, a3, b3} = i[6:0];
            #10;
            total = a3 + b3 + cin;
            check(3, {13'd0, c3, s3});
        end
        for (i = 0; i < 2000; i = i + 1) begin
            {a8, b8} = $random(seed); cin = $random(seed);
            #10;
            total = a8 + b8 + cin;
            check(8, {8'd0, c8, s8});
        end
        for (i = 0; i < 2000; i = i + 1) begin
            {a16, b16} = $random(seed); cin = $random(seed);
            #10;
            total = a16 + b16 + cin;
            check(16, {c16, s16});
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

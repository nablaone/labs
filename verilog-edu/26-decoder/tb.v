`default_nettype none
`timescale 1ns/1ps

// Test for exercise 26: all 8 combinations of en and in, in an order that
// would expose a latch (en drops after every enabled value).
// Don't edit this file.
module tb;
    reg  [1:0] in;
    reg        en;
    wire [3:0] y;

    decoder dut (.in(in), .en(en), .y(y));

    integer checks = 0, fails = 0, i;
    reg [3:0] expected;

    task check;
        begin
            expected = en ? (4'b0001 << in) : 4'b0000;
            checks = checks + 1;
            if (y !== expected) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: en=%b in=%0d -> y expected %b, got %b", en, in, expected, y);
            end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 4; i = i + 1) begin
            in = i[1:0]; en = 1'b1; #10; check;
            en = 1'b0;               #10; check;      // a latch would still show the last value
            in = ~in;                #10; check;
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

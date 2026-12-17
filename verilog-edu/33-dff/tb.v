`default_nettype none
`timescale 1ns/1ps

// Test for exercise 33: 100 clock cycles with random d. In every cycle q is
// checked just after the rising edge, and again late in the cycle after d
// has changed twice more - a flip-flop must ignore those changes.
// Don't edit this file.
module tb;
    reg  clk = 1'b0, d = 1'b0;
    wire q;

    dff dut (.clk(clk), .d(d), .q(q));

    always #5 clk = ~clk;                       // period 10: rising edges at 5, 15, 25, ...

    integer checks = 0, fails = 0, cycle;
    integer seed = 33;
    reg expected;

    task check(input [8*24-1:0] when);
        begin
            checks = checks + 1;
            if (q !== expected) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: cycle %0d, %0s: q expected %b (d at the last rising edge), got %b (d is now %b)",
                             cycle, when, expected, q, d);
            end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (cycle = 0; cycle < 100; cycle = cycle + 1) begin
            @(negedge clk);
            d = $random(seed);                  // the value the next edge should take
            @(posedge clk);
            expected = d;
            #1 check("just after the edge");
            #1 d = ~d;                          // d changes between edges...
            #1 d = $random(seed);               // ...twice
            #1 check("late in the cycle");
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

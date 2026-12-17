`default_nettype none
`timescale 1ns/1ps

// Test for exercise 34: 300 clock cycles with random rst (1 cycle in 6),
// en and d. Checked just after every edge, and late in the cycle after a
// short pulse on rst between edges - which a synchronous reset ignores.
// Don't edit this file.
module tb;
    reg  clk = 1'b0, rst = 1'b0, en = 1'b0, d = 1'b0;
    wire q;

    dffre dut (.clk(clk), .rst(rst), .en(en), .d(d), .q(q));

    always #5 clk = ~clk;

    integer checks = 0, fails = 0, cycle;
    integer seed = 34;
    reg expected = 1'bx;
    reg e_rst, e_en, e_d;                       // the inputs at the last edge

    task check(input [8*24-1:0] when);
        begin
            checks = checks + 1;
            if (q !== expected) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: cycle %0d, %0s: at the edge rst=%b en=%b d=%b -> q expected %b, got %b",
                             cycle, when, e_rst, e_en, e_d, expected, q);
            end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (cycle = 0; cycle < 300; cycle = cycle + 1) begin
            @(negedge clk);
            rst = (cycle < 2) || ($random(seed) % 6 == 0);       // reset at the start, then now and then
            en  = $random(seed);
            d   = $random(seed);
            @(posedge clk);
            e_rst = rst; e_en = en; e_d = d;
            if (rst)     expected = 1'b0;
            else if (en) expected = d;
            #1 check("just after the edge");
            #1 rst = 1'b1;                      // a reset pulse between edges:
            #1 rst = 1'b0;                      // a synchronous reset must ignore it
            #1 check("after a rst pulse");
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

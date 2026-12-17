`default_nettype none
`timescale 1ns/1ps

// Test for exercise 35: 400 clock cycles with random we and d, and a reset
// now and then. q is checked just after every edge.
// Don't edit this file.
module tb;
    reg         clk = 1'b0, rst = 1'b0;
    reg  [1:0]  we = 2'b00;
    reg  [15:0] d = 16'd0;
    wire [15:0] q;

    reg16 dut (.clk(clk), .rst(rst), .we(we), .d(d), .q(q));

    always #5 clk = ~clk;

    integer checks = 0, fails = 0, cycle;
    integer seed = 35;
    reg [15:0] expected, prev;

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (cycle = 0; cycle < 400; cycle = cycle + 1) begin
            @(negedge clk);
            rst = (cycle == 0) || ($random(seed) % 25 == 0);
            we  = $random(seed);
            d   = $random(seed);
            @(posedge clk);
            prev = expected;
            if (rst) expected = 16'h0000;
            else begin
                if (we[0]) expected[7:0]  = d[7:0];
                if (we[1]) expected[15:8] = d[15:8];
            end
            #1;
            checks = checks + 1;
            if (q !== expected) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: cycle %0d: q was %h; rst=%b we=%b%b d=%h -> q expected %h, got %h",
                             cycle, prev, rst, we[1], we[0], d, expected, q);
            end
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

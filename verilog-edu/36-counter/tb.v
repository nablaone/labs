`default_nettype none
`timescale 1ns/1ps

// Test for exercise 36: two counters built from your code, MAX = 10 and
// MAX = 256, sharing en and rst. 1200 cycles: en random (mostly on), a reset
// now and then. Checked every cycle: count after the edge, and wrap before it.
// Don't edit this file.
module tb;
    reg        clk = 1'b0, rst = 1'b0, en = 1'b0;
    wire [7:0] c10, c256;
    wire       w10, w256;

    counter #(.MAX(10))  dut10  (.clk(clk), .rst(rst), .en(en), .count(c10),  .wrap(w10));
    counter #(.MAX(256)) dut256 (.clk(clk), .rst(rst), .en(en), .count(c256), .wrap(w256));

    always #5 clk = ~clk;

    integer checks = 0, fails = 0, cycle, wraps10 = 0;
    integer seed = 36;
    integer m10 = 0, m256 = 0;                  // the model

    task check(input integer max, input [7:0] got, input integer want,
               input gotw, input wantw, input [8*20-1:0] when);
        begin
            checks = checks + 1;
            if (got !== want[7:0] || gotw !== wantw) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: MAX=%0d cycle %0d, %0s: rst=%b en=%b -> expected count=%0d wrap=%b, got count=%0d wrap=%b",
                             max, cycle, when, rst, en, want, wantw, got, gotw);
            end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (cycle = 0; cycle < 1200; cycle = cycle + 1) begin
            @(negedge clk);
            rst = (cycle == 0) || ($random(seed) % 300 == 0);
            en  = ($random(seed) % 5 != 0);             // on 80 % of the time
            #2;                                         // wrap, before the edge
            if (cycle > 0) begin
                check(10,  c10,  m10,  w10,  en && m10 == 9,    "before the edge");
                check(256, c256, m256, w256, en && m256 == 255, "before the edge");
            end
            if (en && m10 == 9 && !rst) wraps10 = wraps10 + 1;
            @(posedge clk);
            if (rst) begin m10 = 0; m256 = 0; end
            else if (en) begin m10 = (m10 + 1) % 10; m256 = (m256 + 1) % 256; end
            #1;
            check(10,  c10,  m10,  w10,  en && m10 == 9,    "after the edge");
            check(256, c256, m256, w256, en && m256 == 255, "after the edge");
        end
        if (wraps10 < 50) begin $display("FAIL: test problem, too few wraps"); fails = fails + 1; end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

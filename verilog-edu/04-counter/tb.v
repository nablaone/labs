`default_nettype none
`timescale 1ns/1ps

module tb;
    reg         clk = 1'b0;
    reg         rst = 1'b1;
    wire [31:0] count;
    integer errors = 0;

    counter dut (.clk(clk), .rst(rst), .count(count));

    always #5 clk = ~clk;   // 10 ns period = 100 MHz

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);

        repeat (2) @(posedge clk);
        #1 if (count !== 0) begin $display("FAIL: count=%0d during reset", count); errors = errors + 1; end

        @(negedge clk) rst = 1'b0;          // release reset between clock edges
        repeat (10) @(posedge clk);         // 10 rising edges
        #1 $display("after 10 clocks: count = %0d", count);
        if (count !== 10) begin $display("FAIL: expected 10"); errors = errors + 1; end

        @(negedge clk) rst = 1'b1;
        @(posedge clk); #1;
        $display("after reset:     count = %0d", count);
        if (count !== 0) begin $display("FAIL: expected 0"); errors = errors + 1; end

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

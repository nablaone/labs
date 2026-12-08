`default_nettype none
`timescale 1ns/1ps

module tb;
    reg  clk = 1'b0, rst = 1'b1, en = 1'b0, d = 1'b0;
    wire q;
    integer errors = 0;

    dff dut (.clk(clk), .rst(rst), .en(en), .d(d), .q(q));

    always #5 clk = ~clk;   // 10 ns clock period

    // Change inputs on the FALLING edge, check after the RISING edge:
    // keeps the testbench away from the moment the flip-flop samples.
    task step(input r, input e, input dd, input exp_q, input [8*24-1:0] what);
        begin
            @(negedge clk); rst = r; en = e; d = dd;
            @(posedge clk); #1;
            $display("%-24s rst=%b en=%b d=%b -> q=%b", what, rst, en, d, q);
            if (q !== exp_q) begin
                $display("FAIL: expected q=%b", exp_q);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);

        step(1, 0, 1, 0, "reset wins");
        step(0, 1, 1, 1, "enabled: load 1");
        step(0, 0, 0, 1, "disabled: hold 1");
        step(0, 1, 0, 0, "enabled: load 0");
        step(0, 0, 1, 0, "disabled: hold 0");
        step(1, 1, 1, 0, "reset again");

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

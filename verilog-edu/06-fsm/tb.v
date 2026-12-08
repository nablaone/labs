`default_nettype none
`timescale 1ns/1ps

module tb;
    localparam IDLE = 2'd0, FETCH = 2'd1, EXEC = 2'd2;

    reg        clk = 1'b0, rst = 1'b1, start = 1'b0;
    wire [1:0] state;
    integer errors = 0;

    fsm dut (.clk(clk), .rst(rst), .start(start), .state(state));

    always #5 clk = ~clk;

    function [8*5-1:0] name(input [1:0] s);
        case (s) IDLE: name = "IDLE"; FETCH: name = "FETCH"; EXEC: name = "EXEC"; default: name = "???"; endcase
    endfunction

    task expect_state(input [1:0] want);
        begin
            @(posedge clk); #1;
            $display("rst=%b start=%b -> %0s", rst, start, name(state));
            if (state !== want) begin $display("FAIL: expected %0s", name(want)); errors = errors + 1; end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);

        expect_state(IDLE);                     // in reset
        @(negedge clk) rst = 1'b0;
        expect_state(IDLE);                     // no start: stay
        expect_state(IDLE);
        @(negedge clk) start = 1'b1;            // one-cycle start pulse
        expect_state(FETCH);
        @(negedge clk) start = 1'b0;
        expect_state(EXEC);
        expect_state(FETCH);                    // FETCH/EXEC loop forever
        expect_state(EXEC);
        @(negedge clk) rst = 1'b1;
        expect_state(IDLE);                     // reset returns to IDLE

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

`default_nettype none
`timescale 1ns/1ps

// Test for exercise 27: all 256 values of req.
// Don't edit this file.
module tb;
    reg  [7:0] req;
    wire [2:0] idx;
    wire       valid;

    prio_enc dut (.req(req), .idx(idx), .valid(valid));

    integer checks = 0, fails = 0, i, k;
    reg [2:0] e_idx;
    reg       e_valid;

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 256; i = i + 1) begin
            req = i[7:0];
            #10;
            e_idx = 3'd0; e_valid = 1'b0;           // the highest set bit, found the slow way
            for (k = 7; k >= 0; k = k - 1)
                if (req[k] && !e_valid) begin e_idx = k[2:0]; e_valid = 1'b1; end
            checks = checks + 1;
            if (idx !== e_idx || valid !== e_valid) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: req=%b -> expected valid=%b idx=%0d, got valid=%b idx=%0d",
                             req, e_valid, e_idx, valid, idx);
            end
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

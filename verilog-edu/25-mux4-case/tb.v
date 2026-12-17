`default_nettype none
`timescale 1ns/1ps

// Test for exercise 25: 64 sets of random data, each with all four values of
// sel; then a check that y follows a change of the data while sel stays put.
// Don't edit this file.
module tb;
    reg  [7:0] a, b, c, d;
    reg  [1:0] sel;
    wire [7:0] y;

    mux4 dut (.a(a), .b(b), .c(c), .d(d), .sel(sel), .y(y));

    integer checks = 0, fails = 0, i, s;
    integer seed = 25;
    reg [7:0] expected;

    task check;
        begin
            case (sel)
                2'd0: expected = a;
                2'd1: expected = b;
                2'd2: expected = c;
                default: expected = d;
            endcase
            checks = checks + 1;
            if (y !== expected) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: a=%h b=%h c=%h d=%h sel=%0d -> y expected %h, got %h",
                             a, b, c, d, sel, expected, y);
            end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 64; i = i + 1) begin
            a = $random(seed); b = $random(seed); c = $random(seed); d = $random(seed);
            for (s = 0; s < 4; s = s + 1) begin
                sel = s[1:0];
                #10;
                check;
            end
        end
        // combinational: y must follow the data, not only sel
        for (s = 0; s < 4; s = s + 1) begin
            sel = s[1:0];
            #10;
            a = ~a; b = ~b; c = ~c; d = ~d;
            #10;
            check;
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

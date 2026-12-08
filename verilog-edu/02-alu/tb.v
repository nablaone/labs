`default_nettype none
`timescale 1ns/1ps

module tb;
    reg  [7:0] a, b;
    reg  [1:0] op;
    wire [7:0] y;
    reg  [7:0] expected;
    integer i, errors = 0, seed = 1;

    alu dut (.a(a), .b(b), .op(op), .y(y));

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);

        for (i = 0; i < 2000; i = i + 1) begin
            a  = $random(seed);     // random 8-bit values (truncated)
            b  = $random(seed);
            op = $random(seed);
            #1;
            case (op)
                2'b00: expected = a + b;
                2'b01: expected = a - b;
                2'b10: expected = a & b;
                2'b11: expected = a | b;
            endcase
            if (y !== expected) begin
                if (errors < 10)    // show only the first few failures
                    $display("FAIL: op=%b a=%h b=%h -> y=%h, expected %h", op, a, b, y, expected);
                errors = errors + 1;
            end
        end

        $display("2000 random ALU operations checked");
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

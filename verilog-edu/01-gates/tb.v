`default_nettype none
`timescale 1ns/1ps

module tb;
    reg  a, b;
    wire y_and, y_or, y_xor, y_nand;
    integer i, errors = 0;

    gates dut (.a(a), .b(b), .y_and(y_and), .y_or(y_or), .y_xor(y_xor), .y_nand(y_nand));

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);

        $display(" a b | and or xor nand");
        for (i = 0; i < 4; i = i + 1) begin
            {a, b} = i[1:0];        // try all four input combinations
            #1;                     // let the gates settle
            $display(" %b %b |  %b   %b   %b   %b", a, b, y_and, y_or, y_xor, y_nand);
            if (y_and !== (a & b) || y_or !== (a | b) || y_xor !== (a ^ b) || y_nand !== ~(a & b)) begin
                $display("FAIL: wrong output for a=%b b=%b", a, b);
                errors = errors + 1;
            end
        end

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

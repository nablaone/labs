`default_nettype none
`timescale 1ns/1ps

// Test for exercise 22: every combination of a and b, every output,
// against the truth tables. Don't edit this file.
module tb;
    reg  a, b;
    wire y_and, y_or, y_xor, y_nand, y_not;

    gates dut (.a(a), .b(b), .y_and(y_and), .y_or(y_or), .y_xor(y_xor),
               .y_nand(y_nand), .y_not(y_not));

    // truth tables, indexed by {a, b}:  ab = 11  10  01  00
    localparam [3:0] T_AND  = 4'b1___0___0___0;
    localparam [3:0] T_OR   = 4'b1___1___1___0;
    localparam [3:0] T_XOR  = 4'b0___1___1___0;
    localparam [3:0] T_NAND = 4'b0___1___1___1;
    localparam [3:0] T_NOT  = 4'b0___0___1___1;      // NOT a: 0 when a = 1

    integer checks = 0, fails = 0, i;

    task check(input [8*6-1:0] name, input got, input expected);
        begin
            checks = checks + 1;
            if (got !== expected) begin
                fails = fails + 1;
                if (fails <= 10)
                    $display("FAIL: a=%b b=%b -> %0s expected %b, got %b", a, b, name, expected, got);
            end
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 4; i = i + 1) begin
            {a, b} = i[1:0];
            #10;
            check("y_and",  y_and,  T_AND[i]);
            check("y_or",   y_or,   T_OR[i]);
            check("y_xor",  y_xor,  T_XOR[i]);
            check("y_nand", y_nand, T_NAND[i]);
            check("y_not",  y_not,  T_NOT[i]);
        end
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

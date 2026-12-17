`default_nettype none
`timescale 1ns/1ps

// Test for exercise 31: every a, every b, every op (262,144 cases), checking
// y, carry and zero. Don't edit this file.
module tb;
    reg  [7:0] a, b;
    reg  [1:0] op;
    wire [7:0] y;
    wire       carry, zero;

    alu dut (.a(a), .b(b), .op(op), .y(y), .carry(carry), .zero(zero));

    integer checks = 0, fails = 0, i, j, k;
    integer seen [0:3];                         // failures per op
    reg [7:0] e_y;
    reg       e_c;
    reg [8*3-1:0] name;

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (k = 0; k < 4; k = k + 1) seen[k] = 0;
        for (k = 0; k < 4; k = k + 1)
            for (i = 0; i < 256; i = i + 1)
                for (j = 0; j < 256; j = j + 1) begin
                    op = k[1:0]; a = i[7:0]; b = j[7:0];
                    #1;
                    case (k)
                        0: begin e_y = i + j;  e_c = (i + j) > 255; name = "ADD"; end
                        1: begin e_y = i - j;  e_c = (i >= j);      name = "SUB"; end
                        2: begin e_y = a & b;  e_c = 1'b0;          name = "AND"; end
                        default: begin e_y = a | b;  e_c = 1'b0;    name = "OR "; end
                    endcase
                    checks = checks + 1;
                    if (y !== e_y || carry !== e_c || zero !== (e_y == 8'd0)) begin
                        fails = fails + 1;
                        seen[k] = seen[k] + 1;
                        if (seen[k] <= 3)               // a few per operation
                            $display("FAIL: %0s a=%0d b=%0d -> expected y=%0d carry=%b zero=%b, got y=%0d carry=%b zero=%b",
                                     name, a, b, e_y, e_c, e_y == 8'd0, y, carry, zero);
                    end
                end
        for (k = 0; k < 4; k = k + 1)
            if (seen[k] != 0) $display("  op %0d: %0d cases wrong", k, seen[k]);
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

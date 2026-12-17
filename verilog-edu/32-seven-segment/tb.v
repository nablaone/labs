`default_nettype none
`timescale 1ns/1ps

// Test for exercise 32: all 16 digits. A wrong digit is drawn next to the
// right one; at the end the whole row 0-F is drawn as your decoder lights it.
// Don't edit this file.
module tb;
    reg  [3:0] hex;
    wire [6:0] seg;

    seg7 dut (.hex(hex), .seg(seg));

    //                             gfedcba
    reg [6:0] want [0:15];
    initial begin
        want[0]  = 7'b0111111;  want[1]  = 7'b0000110;  want[2]  = 7'b1011011;  want[3]  = 7'b1001111;
        want[4]  = 7'b1100110;  want[5]  = 7'b1101101;  want[6]  = 7'b1111101;  want[7]  = 7'b0000111;
        want[8]  = 7'b1111111;  want[9]  = 7'b1101111;  want[10] = 7'b1110111;  want[11] = 7'b1111100;
        want[12] = 7'b0111001;  want[13] = 7'b1011110;  want[14] = 7'b1111001;  want[15] = 7'b1110001;
    end

    reg [6:0] got [0:15];
    integer checks = 0, fails = 0, i, row;

    // one row (0: top, 1: middle, 2: bottom) of a digit, 3 characters
    task draw(input [6:0] s, input integer r);
        begin
            if (r == 0)      $write(" %s ", s[0] ? "_" : " ");
            else if (r == 1) $write("%s%s%s", s[5] ? "|" : " ", s[6] ? "_" : " ", s[1] ? "|" : " ");
            else             $write("%s%s%s", s[4] ? "|" : " ", s[3] ? "_" : " ", s[2] ? "|" : " ");
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        for (i = 0; i < 16; i = i + 1) begin
            hex = i[3:0];
            #10;
            got[i] = seg;
            checks = checks + 1;
            if (seg !== want[i]) begin
                fails = fails + 1;
                $display("FAIL: hex=%h -> expected seg=%b, got %b      expected  got", hex, want[i], seg);
                for (row = 0; row < 3; row = row + 1) begin
                    $write("                                                    ");
                    draw(want[i], row); $write("       "); draw(seg, row); $write("\n");
                end
            end
        end
        $display("\nyour decoder shows:");
        for (row = 0; row < 3; row = row + 1) begin
            for (i = 0; i < 16; i = i + 1) begin draw(got[i], row); $write(" "); end
            $write("\n");
        end
        $display("");
        if (fails == 0) $display("PASS: all %0d checks", checks);
        else            $display("FAIL: %0d of %0d checks wrong", fails, checks);
        $finish;
    end
endmodule

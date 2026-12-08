`default_nettype none
`timescale 1ns/1ps

module tb;
    reg  clk = 1'b0, a = 1'b0;
    wire nb_b, nb_c, bl_b, bl_c;
    integer cycle, errors = 0;
    reg [7:0] pattern = 8'b0000_0100;   // a single 1 travelling through
    reg [1:0] hist = 2'b00;             // a at the last 2 clock edges (hist[0] = newest)

    shift_nb u_nb (.clk(clk), .a(a), .b(nb_b), .c(nb_c));
    shift_bl u_bl (.clk(clk), .a(a), .b(bl_b), .c(bl_c));

    always #5 clk = ~clk;

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);

        $display("cycle  a | <=: b c | = : b c");
        for (cycle = 0; cycle < 8; cycle = cycle + 1) begin
            @(negedge clk) a = pattern[cycle];
            @(posedge clk) #1;
            hist = {hist[0], a};
            $display("  %0d    %b |     %b %b |     %b %b", cycle, a, nb_b, nb_c, bl_b, bl_c);
            if (cycle >= 1 && nb_c !== hist[1]) begin $display("FAIL: <= version is not 2 stages"); errors = errors + 1; end
            if (bl_c !== hist[0]) begin $display("FAIL: =  version is not 1 stage");  errors = errors + 1; end
        end

        $display("<= : c follows a after 2 clocks (two flip-flops)");
        $display("=  : c follows a after 1 clock  (the second stage disappeared)");
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

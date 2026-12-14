`default_nettype none
`timescale 1ns/1ps

module tb;
    reg         clk = 1'b0, we = 1'b0;
    reg  [4:0]  waddr = 5'd0, raddr1 = 5'd0, raddr2 = 5'd0;
    reg  [31:0] wdata = 32'd0;
    wire [31:0] rdata1, rdata2;
    reg  [31:0] model [0:31];      // reference model: what each register should hold
    integer i, errors = 0, checks = 0, seed = 1;

    regfile dut (.clk(clk), .we(we), .waddr(waddr), .wdata(wdata),
                 .raddr1(raddr1), .rdata1(rdata1), .raddr2(raddr2), .rdata2(rdata2));

    always #5 clk = ~clk;

    // Compare both read ports against the model.
    task check(input [8*28-1:0] what);
        begin
            checks = checks + 1;
            if (rdata1 !== model[raddr1] || rdata2 !== model[raddr2]) begin
                if (errors < 10)
                    $display("FAIL %0s: x%0d=%h (want %h)  x%0d=%h (want %h)", what,
                             raddr1, rdata1, model[raddr1], raddr2, rdata2, model[raddr2]);
                errors = errors + 1;
            end
        end
    endtask

    // One clock cycle: set inputs on the falling edge, check the reads before
    // the rising edge (old contents), update the model at the edge, check again.
    task cycle(input w, input [4:0] wa, input [31:0] wd, input [4:0] ra1, input [4:0] ra2);
        begin
            @(negedge clk) begin we = w; waddr = wa; wdata = wd; raddr1 = ra1; raddr2 = ra2; end
            #1 check("before edge");
            @(posedge clk) if (w && wa != 5'd0) model[wa] = wd;
            #1 check("after edge");
        end
    endtask

    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(0, tb);
        model[0] = 32'd0;
        for (i = 1; i < 32; i = i + 1) model[i] = 32'hx;   // no reset: unknown

        // 1. Fill x1..x31 with a recognisable pattern: x5 = 0x05050505, ...
        for (i = 1; i < 32; i = i + 1)
            cycle(1, i[4:0], {4{i[7:0]}}, i[4:0], 5'd0);
        $display("filled x1..x31");

        // 2. Two read ports at once.
        cycle(0, 0, 0, 5'd3, 5'd17);
        $display("read  x3=%h  x17=%h", rdata1, rdata2);

        // 3. x0 is hard-wired to zero: a write to it has no visible effect.
        cycle(1, 5'd0, 32'hdeadbeef, 5'd0, 5'd0);
        $display("write x0 <- deadbeef, read x0=%h x0=%h", rdata1, rdata2);

        // 4. Read the register being written: old value before the edge, new after.
        @(negedge clk) begin we = 1; waddr = 5'd7; wdata = 32'hcafef00d; raddr1 = 5'd7; raddr2 = 5'd7; end
        #1 $display("write x7 <- cafef00d, before edge: x7=%h", rdata1);
        check("write-read, before edge");
        @(posedge clk) model[7] = 32'hcafef00d;
        #1 $display("                       after edge:  x7=%h", rdata1);
        check("write-read, after edge");

        // 5. Random: 1000 cycles of random writes and reads, checked against the model.
        for (i = 0; i < 1000; i = i + 1)
            cycle($random(seed), $random(seed), $random(seed), $random(seed), $random(seed));
        $display("1000 random cycles");

        $display("%0d checks", checks);
        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

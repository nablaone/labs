`default_nettype none
`timescale 1ns/1ps
// wb_cache with the SDRAM controller behind it: random reads and writes over all 8 MB,
// chosen so that they often fall on the same lines of the cache. Every read must give what
// was written last, and in the end the chip itself must have it all. (The chip's
// timing rules are checked in sim/computer.cpp.)
module tb;
    reg clk = 0, por = 1, stb = 0, we = 0;  reg [22:0] adr = 0;  reg [7:0] wdat = 0;
    wire [7:0] rdat;  wire ack;
    wire ready, start, done, ras_n, cas_n, we_n, oe;  wire [31:0] q, dq_o;  reg [31:0] dq_i = 0;
    wire [1:0] ba;  wire [10:0] a;  wire [3:0] dqm;
    always #20 clk = ~clk;
    wb_cache u_cache (.clk(clk), .por(por), .wb_stb_i(stb), .wb_we_i(we), .wb_adr_i(adr), .wb_dat_i(wdat),
        .wb_dat_o(rdat), .wb_ack_o(ack), .ram_ready(ready), .ram_start(start), .ram_q(q), .ram_done(done));
    sdram #(.POWERUP(13'd4200)) u_dram (.clk(clk), .por(por), .ready(ready), .start(start), .we(we), .adr(adr), .d(wdat),
        .q(q), .done(done), .sd_cke(), .sd_cs_n(), .sd_ras_n(ras_n), .sd_cas_n(cas_n), .sd_we_n(we_n),
        .sd_ba(ba), .sd_a(a), .sd_dqm(dqm), .sd_dq_o(dq_o), .sd_dq_oe(oe), .sd_dq_i(dq_i));

    // the chip
    reg [31:0] mem [0:2097151];  reg [10:0] row [0:3];  reg [31:0] later = 0;  reg have = 0;
    wire [20:0] word = {ba, row[ba], a[7:0]};
    integer i, errors = 0, hits = 0, reads = 0, writes = 0, t;
    always @(negedge clk) begin
        dq_i <= have ? later : $random;  have <= 0;
        case ({ras_n, cas_n, we_n})
            3'b011: row[ba] <= a;
            3'b101: begin later <= mem[word]; have <= 1; end
            3'b100: for (i = 0; i < 4; i = i + 1) if (!dqm[i]) mem[word][8*i +: 8] <= dq_o[8*i +: 8];
            default: ;
        endcase
    end

    reg [7:0] want [0:8388607];
    task bus(input w_, input [22:0] a_, input [7:0] d); begin
        @(negedge clk); stb = 1; we = w_; adr = a_; wdat = d; t = 0; #1;
        @(posedge clk); #1; t = 1;
        while (!ack && t < 6000) begin @(posedge clk); #1; t = t + 1; end
        if (t == 6000) begin $display("FAIL: no ack"); errors = errors + 1; end
        if (!w_ && rdat !== want[a_]) begin
            errors = errors + 1;  if (errors < 6) $display("FAIL: %h reads %h, not %h", a_, rdat, want[a_]);
        end
        if (w_) begin want[a_] = d; writes = writes + 1; end
        else begin reads = reads + 1; if (t == 1) hits = hits + 1; end
        @(posedge clk); #1; stb = 0;
        repeat ($random & 1) @(posedge clk);
    end endtask
    integer n;  reg [22:0] x;
    initial begin
        for (n = 0; n < 2097152; n = n + 1) begin
            mem[n] = n * 32'h9E3779B1;  {want[4*n+3], want[4*n+2], want[4*n+1], want[4*n]} = mem[n];
        end
        repeat (4) @(posedge clk);  por = 0;
        for (n = 0; n < 60000; n = n + 1) begin
            // one of 4 areas of the memory, one of 32 bytes at the start or the end of the cache
            x = {$random} % 8388608;
            if (n % 8 != 0) x = {x[22:21], 8'd0, {8{x[5]}}, x[4:0]};
            bus($random % 3 == 0, x, $random);
        end
        repeat (20) @(posedge clk);
        for (n = 0; n < 2097152; n = n + 1)
            if (mem[n] !== {want[4*n+3], want[4*n+2], want[4*n+1], want[4*n]}) errors = errors + 1;
        if (errors == 0 && hits > reads / 8)
            $display("PASS cache: %0d reads (%0d hits), %0d writes, the SDRAM is up to date", reads, hits, writes);
        else $display("FAIL: %0d errors, %0d hits", errors, hits);
        $finish;
    end
endmodule

`default_nettype none
`timescale 1ns/1ps
// wb_cache with the SDRAM controller behind it: random reads and writes over all 8 MB,
// chosen so that they often fall on the same lines of the cache. Every read must give what
// was written last, and in the end the chip itself must have it all. (The chip's
// timing rules are checked in sim/computer.cpp.) At the same time the other two ports are
// busy: scan reads 16 words at a time and checks them, draw writes pixels in its own area.
module tb;
    reg clk = 0, por = 1, stb = 0, we = 0;  reg [22:0] adr = 0;  reg [7:0] wdat = 0;
    wire [7:0] rdat;  wire ack;
    wire ready, start, valid, ram_we, ras_n, cas_n, we_n, oe;  wire [31:0] q, dq_o;
    wire cpu_req, cpu_ack, cpu_valid, scan_ack, scan_valid, draw_ack;
    reg  scan_req = 0, draw_req = 0;  reg [22:0] scan_adr = 0, draw_adr = 0;  reg [7:0] draw_d = 0;
    wire [22:0] ram_adr;  wire [7:0] ram_d;  wire [4:0] len;
     reg [31:0] dq_i = 0;
    wire [1:0] ba;  wire [10:0] a;  wire [3:0] dqm;
    always #20 clk = ~clk;
    wb_cache u_cache (.clk(clk), .por(por), .wb_stb_i(stb), .wb_we_i(we), .wb_adr_i(adr), .wb_dat_i(wdat),
        .wb_dat_o(rdat), .wb_ack_o(ack), .ram_req(cpu_req), .ram_ack(cpu_ack), .ram_q(q), .ram_valid(cpu_valid));
    sdram_ports u_ports (.clk(clk), .por(por),
        .scan_req(scan_req), .scan_adr(scan_adr), .scan_ack(scan_ack), .scan_valid(scan_valid),
        .cpu_req(cpu_req), .cpu_we(we), .cpu_adr(adr), .cpu_d(wdat), .cpu_ack(cpu_ack), .cpu_valid(cpu_valid),
        .draw_req(draw_req), .draw_adr(draw_adr), .draw_d(draw_d), .draw_ack(draw_ack),
        .ready(ready), .start(start), .we(ram_we), .adr(ram_adr), .d(ram_d), .len(len), .valid(valid));
    sdram #(.POWERUP(13'd4200)) u_dram (.clk(clk), .por(por), .ready(ready), .start(start), .we(ram_we), .adr(ram_adr), .d(ram_d),
        .len(len), .q(q), .valid(valid), .sd_cke(), .sd_cs_n(), .sd_ras_n(ras_n), .sd_cas_n(cas_n), .sd_we_n(we_n),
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
    // ---- the other two ports. draw writes to $700000-$70FFFF, scan reads $600000-$6FFFFF;
    // the CPU's random addresses leave both areas alone.
    integer pixels = 0, bursts = 0, words = 0;
    reg run = 0, stop = 0;                   // stop: finish, but begin nothing new
    always @(posedge clk) if (run) begin
        if (draw_req && draw_ack) begin want[draw_adr] = draw_d; pixels = pixels + 1; draw_req <= 0; end
        else if (!draw_req && !stop && $random % 4 != 0) begin draw_req <= 1; draw_adr <= {7'b1110000, 16'd0} + ({$random} % 65536); draw_d <= $random; end
        if (scan_req && scan_ack) begin scan_req <= 0; words = 0; bursts = bursts + 1; end
        else if (!scan_req && !stop && words == 16 && $random % 32 == 0) begin scan_req <= 1; scan_adr <= {3'b110, 14'd0, 6'd0} + (({$random} % 16384) * 64); end
        if (scan_valid) begin
            if (q !== {want[scan_adr+4*words+3], want[scan_adr+4*words+2], want[scan_adr+4*words+1], want[scan_adr+4*words]}) begin
                errors = errors + 1; if (errors < 6) $display("FAIL: scan word %0d of %h: %h", words, scan_adr, q); end
            words = words + 1;
        end
    end
    integer n;  reg [22:0] x;
    initial begin
        for (n = 0; n < 2097152; n = n + 1) begin
            mem[n] = n * 32'h9E3779B1;  {want[4*n+3], want[4*n+2], want[4*n+1], want[4*n]} = mem[n];
        end
        repeat (4) @(posedge clk);  por = 0;  words = 16;  run = 1;
        for (n = 0; n < 60000; n = n + 1) begin
            // one of 4 areas of the memory, one of 32 bytes at the start or the end of the cache
            x = {$random} % 8388608;
            if (n % 8 != 0) x = {x[22:21], 8'd0, {8{x[5]}}, x[4:0]};
            if (x[22:21] == 2'b11) x[22] = 0;                   // the other ports' areas
            bus($random % 3 == 0, x, $random);
        end
        stop = 1;  repeat (200) @(posedge clk);
        for (n = 0; n < 2097152; n = n + 1)
            if (mem[n] !== {want[4*n+3], want[4*n+2], want[4*n+1], want[4*n]}) begin
                errors = errors + 1;  if (errors < 6) $display("FAIL: the SDRAM has %h at %h", mem[n], 4 * n);
            end
        if (errors == 0 && hits > reads / 8 && bursts > 1000 && pixels > 10000)
            $display("PASS cache: %0d reads (%0d hits), %0d writes, %0d pixels, %0d bursts", reads, hits, writes, pixels, bursts);
        else $display("FAIL: %0d errors, %0d hits", errors, hits);
        $finish;
    end
endmodule

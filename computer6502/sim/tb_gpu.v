`default_nettype none
`timescale 1ns/1ps
// wb_gpu with a memory that sometimes lets it wait: lines, points and characters in the right
// colours, erasing, the order of the commands, clipping; and the picture that goes to the
// monitor is the one in the memory.
module tb;
    reg clk = 0, rst = 1, stb = 0, we = 0;
    reg [3:0] adr = 0;  reg [7:0] wdat = 0;
    wire [7:0] rdat;  wire ack;
    integer errors = 0, i, a, n, x, y;
    always #5 clk = ~clk;
    wire draw_req, scan_req, hs, vs, de;  wire [22:0] draw_adr, scan_adr;  wire [7:0] draw_d, pixel;
    reg  draw_ack = 0, scan_ack = 0, scan_valid = 0;  reg [31:0] scan_q = 0;
    wb_gpu dut (.clk(clk), .rst(rst), .vid_rst(rst), .wb_stb_i(stb), .wb_we_i(we), .wb_adr_i(adr),
                .wb_dat_i(wdat), .wb_dat_o(rdat), .wb_ack_o(ack),
                .draw_req(draw_req), .draw_adr(draw_adr), .draw_d(draw_d), .draw_ack(draw_ack),
                .scan_req(scan_req), .scan_adr(scan_adr), .scan_ack(scan_ack), .scan_valid(scan_valid), .scan_q(scan_q),
                .vid_hsync(hs), .vid_vsync(vs), .vid_de(de), .vid_pixel(pixel));

    // ---- the memory: 256 rows of 512 bytes ----
    reg [7:0] mem [0:131071];
    integer left = 0;  reg [16:0] sa = 0;
    reg scan_req_seen = 0;                      // the words start a clock after ack
    always @(negedge clk) begin                 // ack is there for one rising edge
        draw_ack <= draw_req && !draw_ack && $random % 3 == 0;
        if (scan_req && !scan_ack && left == 0 && $random % 8 == 0) begin
            scan_ack <= 1;  sa = scan_adr[16:0];  left = 16;
            if (scan_adr[22:17] !== 6'b010000) begin $display("FAIL: scan address"); errors = errors + 1; end
        end else scan_ack <= 0;
        scan_valid <= 0;
        if (left != 0 && !scan_req_seen) begin
            scan_valid <= 1;  scan_q <= {mem[sa+3], mem[sa+2], mem[sa+1], mem[sa]};  sa = sa + 4;  left = left - 1;
        end
    end
    always @(posedge clk) scan_req_seen <= scan_ack;
    always @(posedge clk) if (draw_req && draw_ack) begin
        mem[draw_adr[16:0]] <= draw_d;
        if (draw_adr[22:17] !== 6'b010000 || draw_adr[8:0] >= 320 || draw_adr[16:9] >= 200) begin
            $display("FAIL: pixel at %h", draw_adr); errors = errors + 1; end
    end

    task bus(input w, input [3:0] ad, input [7:0] d); begin
        @(negedge clk); stb = 1; we = w; adr = ad; wdat = d;
        @(negedge clk); stb = 0; @(negedge clk);
    end endtask
    task idle; begin rdat_busy; while (rdat[1]) rdat_busy; end endtask
    task rdat_busy; bus(0, 6, 0); endtask
    task line(input [8:0] x0, input [7:0] y0, input [8:0] x1, input [7:0] y1); begin
        bus(1, 0, x0[7:0]); bus(1, 1, x0[8]); bus(1, 2, y0);
        bus(1, 3, x1[7:0]); bus(1, 4, x1[8]); bus(1, 5, y1);
    end endtask
    task want(input integer w, input [7:0] c, input [8*30-1:0] what); begin
        idle; n = 0;
        for (y = 0; y < 200; y = y + 1) for (x = 0; x < 320; x = x + 1) if (mem[{y[7:0], x[8:0]}] === c) n = n + 1;
        if (n != w) begin $display("FAIL: %0s: %0d pixels, expected %0d", what, n, w); errors = errors + 1; end
    end endtask
    task fan; for (i = 0; i < 12; i = i + 1) line(280, 40, 245 + 6 * i, (i & 1) ? 5 : 75); endtask

    // ---- the monitor: compares every frame while `watch` is 1 ----
    integer mx = 0, my = 0, frames = 0, wrong = 0;  reg de_q = 0, vs_q = 1, watch = 0;
    reg [7:0] exp;
    always @(posedge clk) begin
        de_q <= de;  vs_q <= vs;
        if (de) begin
            exp = (my >= 40 && my < 440) ? mem[((my - 40) / 2) * 512 + mx / 2] : 8'h25;
            if (watch && pixel !== exp) begin wrong = wrong + 1; if (wrong < 5) $display("FAIL: monitor %0d,%0d: %h, not %h", mx, my, pixel, exp); end
            mx = mx + 1;
        end else if (de_q) begin mx = 0; my = my + 1; end
        if (vs_q && !vs) begin my = 0; if (watch) frames = frames + 1; end
    end

    initial begin
        for (a = 0; a < 131072; a = a + 1) mem[a] = 8'h01;
        repeat (3) @(posedge clk); rst = 0;
        fan; bus(1, 8, 100); idle; want(0, 8'h00, "no other colour");
        n = 0; for (a = 0; a < 131072; a = a + 1) if (mem[a] === 8'hFF) n = n + 1;
        if (n < 300) begin $display("FAIL: nothing drawn"); errors = errors + 1; end
        bus(1, 10, 2); bus(0, 10, 0);
        if (rdat !== 8'h02) begin $display("FAIL: MODE %h", rdat); errors = errors + 1; end
        fan; bus(1, 8, 100); want(64000, 8'h01, "all erased");
        bus(1, 10, 0); line(10, 50, 109, 50); line(50, 10, 50, 109); want(199, 8'hFF, "a cross");
        bus(1, 10, 2); line(10, 50, 109, 50); want(99, 8'hFF, "one line of it");
        // each command keeps the colour it was sent with; a later one is on top
        bus(1, 10, 0); bus(1, 7, 1);                                         // HOLD
        bus(1, 11, 8'hE0); line(100, 150, 199, 150);
        bus(1, 11, 8'h1C); line(150, 120, 150, 179);
        bus(1, 11, 8'h03); bus(1, 12, 8'h25); bus(1, 10, 1); bus(1, 0, 200); bus(1, 1, 0); bus(1, 2, 20); bus(1, 9, "A");
        bus(1, 0, 60); bus(1, 1, 1); bus(1, 2, 196); bus(1, 9, "B"); bus(1, 9, "C");      // half outside
        bus(1, 11, 8'hAA); bus(1, 12, 8'h25); bus(1, 7, 0);
        want(99, 8'hE0, "red"); want(60, 8'h1C, "green, on top"); want(0, 8'hAA, "not sent yet");
        idle; i = 0; for (y = 20; y < 28; y = y + 1) for (x = 200; x < 208; x = x + 1) if (mem[{y[7:0], x[8:0]}] === 8'h03 || mem[{y[7:0], x[8:0]}] === 8'h25) i = i + 1;
        if (i != 64) begin $display("FAIL: character cell: %0d", i); errors = errors + 1; end
        // the monitor: a picture in which every pixel tells where it is
        for (y = 0; y < 200; y = y + 1) for (x = 0; x < 320; x = x + 1) mem[{y[7:0], x[8:0]}] = x * 7 + y * 31 + (x >> 5);
        @(negedge vs); @(posedge clk); #1; watch = 1; @(negedge vs); @(posedge clk); #1; watch = 0;
        errors = errors + wrong;
        if (frames != 1) begin $display("FAIL: %0d frames", frames); errors = errors + 1; end
        if (errors == 0) $display("PASS gpu: lines, points, characters, colours, a whole frame"); else $display("FAIL");
        $finish;
    end
endmodule

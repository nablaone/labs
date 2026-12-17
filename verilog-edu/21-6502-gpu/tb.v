`default_nettype none
`timescale 1ns/1ps

// The board around the GPU SoC:
//   - the SPI flash chip with the firmware, a serial terminal on the UART;
//   - a VGA monitor: from hsync, vsync and the pixel wire only, it checks the
//     timing and captures one frame -> build/screen.pbm;
//   - a REFERENCE: every line the CPU sends is logged, and the testbench draws
//     them itself (Bresenham, written again here) - the captured screen must
//     match it pixel for pixel;
//   - GPU probes: each engine's lines, pixels and stalls (its memory bank was
//     taken); every line must have been drawn with exactly as many pixels as
//     it has; the two runs timed.
// make one / make oneport: the same with 1 engine / 4 engines on 1 memory port.
module tb;
    parameter ENGINES = 4;
    parameter BANKS   = 4;

    reg  clk = 1'b0, rst = 1'b1;
    wire uart_tx, spi_cs_n, spi_sck, spi_mosi, spi_miso;
    wire vga_hsync, vga_vsync, vga_pixel;

    always #19.861 clk = ~clk;

    soc #(.ENGINES(ENGINES), .BANKS(BANKS)) u_soc (.clk(clk), .rst(rst),
               .uart_tx(uart_tx), .uart_rx(1'b1),
               .spi_cs_n(spi_cs_n), .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
               .vga_hsync(vga_hsync), .vga_vsync(vga_vsync), .vga_pixel(vga_pixel));

    spiflash_model #(.INIT_FILE("firmware/flash.hex"))
        u_flash (.cs_n(spi_cs_n), .sck(spi_sck), .mosi(spi_mosi), .miso(spi_miso));

    localparam integer BIT = 16 * 14;                // clocks per UART bit (divisor 14)
    localparam integer LINES = 132;                  // per picture

    integer errors = 0;

    // ---- terminal ----------------------------------------------------------------
    reg [8*128-1:0] text = 0;
    integer         b;
    reg [7:0]       ch;
    always begin
        @(negedge uart_tx);
        repeat (BIT / 2) @(posedge clk);
        if (!uart_tx) begin
            for (b = 0; b < 8; b = b + 1) begin
                repeat (BIT) @(posedge clk);
                ch[b] = uart_tx;
            end
            repeat (BIT) @(posedge clk);
            $write("%c", ch);
            text = {text[8*127-1:0], ch};
        end
    end

    // ---- the CPU: instructions and the final JMP-to-itself -------------------------
    integer clocks = 0, instr = 0;
    reg [15:0] last_fetch = 16'hFFFF;
    reg        halted = 1'b0;
    always @(posedge clk) if (!rst && !halted) begin
        clocks = clocks + 1;
        if (u_soc.sync && u_soc.rdy) begin
            instr = instr + 1;
            if (u_soc.haddr == last_fetch) halted = 1'b1;
            last_fetch = u_soc.haddr;
        end
    end

    // ---- the GPU -------------------------------------------------------------------
    // the lines, as they enter the FIFO
    integer    ncmd = 0;
    reg [8:0]  cx0 [0:511], cx1 [0:511];
    reg [7:0]  cy0 [0:511], cy1 [0:511];
    // runs: the firmware writes CTRL at the start of run 1, before run 2's
    // queueing, and to let run 2 go
    integer    nmark = 0, t_full = 0, run1_end = 0, run2_end = 0;
    integer    mark [0:2];
    integer    lines_e [0:3], pix_e [0:3], stall_e [0:3];
    integer    eb_run1 = 0, eb_run2 = 0;            // engine-clocks busy, per run
    integer    e;
    initial for (e = 0; e < 4; e = e + 1) begin lines_e[e] = 0; pix_e[e] = 0; stall_e[e] = 0; end

    always @(posedge clk) if (!rst) begin
        if (u_soc.u_gpu.push) begin
            cx0[ncmd] = u_soc.u_gpu.x0;  cy0[ncmd] = u_soc.u_gpu.y0;
            cx1[ncmd] = u_soc.u_gpu.x1;  cy1[ncmd] = u_soc.pwdata;
            ncmd = ncmd + 1;
        end
        if (u_soc.psel_gpu && u_soc.penable && u_soc.pwrite && u_soc.paddr[2:0] == 3'd7) begin
            if (nmark < 3) mark[nmark] = clocks;
            nmark = nmark + 1;
        end
        if (u_soc.psel_gpu && u_soc.penable && u_soc.pwrite && u_soc.paddr[2:0] == 3'd5 &&
            u_soc.u_gpu.full) begin
            $display("FAIL: a line was sent into a full FIFO"); errors = errors + 1;
        end
        if (u_soc.u_gpu.full) t_full = t_full + 1;
        for (e = 0; e < ENGINES; e = e + 1) begin
            if (u_soc.u_gpu.start[e]) lines_e[e] = lines_e[e] + 1;
            if (u_soc.u_gpu.gnt[e])   pix_e[e]   = pix_e[e] + 1;
            if (u_soc.u_gpu.req[e] && !u_soc.u_gpu.gnt[e]) stall_e[e] = stall_e[e] + 1;
            if (u_soc.u_gpu.busy[e]) begin
                if (run1_end == 0) eb_run1 = eb_run1 + 1; else eb_run2 = eb_run2 + 1;
            end
        end
        if (run1_end == 0 && ncmd == LINES && !u_soc.u_gpu.busy_any) run1_end = clocks;
        if (run2_end == 0 && ncmd == 2 * LINES && !u_soc.u_gpu.busy_any && nmark >= 3)
            run2_end = clocks;
    end

    // ---- the reference picture: Bresenham again, in plain Verilog ------------------
    reg     ref_pic [0:319][0:199];
    integer steps = 0;                               // pixels in all lines
    task ref_line(input integer xa, input integer ya, input integer xb, input integer yb);
        integer dx, dy, sx, sy, err, e2, x, y, done;
        begin
            dx = (xb > xa) ? xb - xa : xa - xb;   sx = (xa < xb) ? 1 : -1;
            dy = (yb > ya) ? ya - yb : yb - ya;   sy = (ya < yb) ? 1 : -1;
            err = dx + dy;  x = xa;  y = ya;  done = 0;
            while (!done) begin
                ref_pic[x][y] = 1'b1;
                steps = steps + 1;
                if (x == xb && y == yb) done = 1;
                else begin
                    e2 = 2 * err;
                    if (e2 >= dy) begin err = err + dy; x = x + sx; end
                    if (e2 <= dx) begin err = err + dx; y = y + sy; end
                end
            end
        end
    endtask

    // ---- monitor: VGA timing from the sync wires ---------------------------------
    integer now = 0, h_last = -1, v_last = -1, h_period = 0, v_period = 0;
    reg     hs_prev = 1'b1, vs_prev = 1'b1;
    always @(posedge clk) begin
        now = now + 1;
        if (hs_prev && !vga_hsync) begin
            if (h_last >= 0) h_period = now - h_last;
            h_last = now;
        end
        if (vs_prev && !vga_vsync) begin
            if (v_last >= 0) v_period = now - v_last;
            v_last = now;
        end
        hs_prev = vga_hsync;
        vs_prev = vga_vsync;
    end

    // ---- monitor: capture one frame ---------------------------------------------
    // vsync falls at line 490, column 0; visible line 0 begins 35 lines later.
    reg screen [0:639][0:479];
    integer x, y, a, f, hs_bad = 0, pix_bad = 0, pixels = 0, ref_pixels = 0;

    task wait_vsync;
        reg prev;
        begin
            prev = 1'b0;
            while (!(prev && !vga_vsync)) begin prev = vga_vsync; @(posedge clk); end
        end
    endtask

    task capture;
        begin
            wait_vsync;
            repeat (35 * 800) @(posedge clk);
            for (y = 0; y < 480; y = y + 1)
                for (x = 0; x < 800; x = x + 1) begin
                    if (x < 640) screen[x][y] = vga_pixel;
                    if (vga_hsync !== (x < 656 || x >= 752)) hs_bad = hs_bad + 1;
                    @(posedge clk);
                end
        end
    endtask

    // ---- watchdog -----------------------------------------------------------------
    initial begin
        #(3_000_000 * 39.722);
        $display("\nFAIL: timeout after 3,000,000 clocks (text so far above)");
        $display("CPU at %h; GPU: %0d lines sent, FIFO %0d, busy %b", u_soc.haddr, ncmd,
                 u_soc.u_gpu.count, u_soc.u_gpu.busy);
        $finish;
    end

    // ---- the run ----------------------------------------------------------------
    integer r1, r2q, r2, pix_total, stall_total;
    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(1, tb);
        $dumpvars(1, u_soc.u_gpu);                   // the GPU's top level
        repeat (4) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        wait (halted);
        repeat (20 * BIT) @(posedge clk);            // the last characters
        $display("");

        r1  = run1_end - mark[0];
        r2q = mark[2] - mark[1];
        r2  = run2_end - mark[2];
        pix_total = 0; stall_total = 0;
        for (e = 0; e < ENGINES; e = e + 1) begin
            pix_total = pix_total + pix_e[e]; stall_total = stall_total + stall_e[e];
        end
        $display("GPU: %0d engine(s), %0d VRAM bank(s); %0d lines, %0d pixels written", ENGINES, BANKS,
                 ncmd, pix_total);
        for (e = 0; e < ENGINES; e = e + 1)
            $display("  engine %0d: %3d lines, %5d pixels, %5d stall clocks (bank taken)",
                     e, lines_e[e], pix_e[e], stall_e[e]);
        $display("run 1, streamed: %0d clocks, the engines %0d%% busy (the CPU sends a line every %0d clocks)",
                 r1, eb_run1 * 100 / (r1 * ENGINES), r1 / LINES);
        $display("run 2, queued:   CPU filled the FIFO in %0d clocks; the GPU then drew in %0d clocks = %0d.%02d pixels per clock",
                 r2q, r2, pix_total / 2 / r2, pix_total / 2 * 100 / r2 % 100);
        $display("CPU: %0d instructions in %0d clocks; flash cache %0d hits, %0d misses; waited on a full FIFO %0d clocks",
                 instr, clocks, u_soc.u_cache.hits, u_soc.u_cache.misses, t_full);

        // every line drawn completely, once: the reference counts the pixels too
        for (x = 0; x < 320; x = x + 1) for (y = 0; y < 200; y = y + 1) ref_pic[x][y] = 1'b0;
        for (a = 0; a < ncmd; a = a + 1) ref_line(cx0[a], cy0[a], cx1[a], cy1[a]);
        if (pix_total != steps) begin
            $display("FAIL: %0d pixels written, the lines have %0d", pix_total, steps); errors = errors + 1;
        end
        if (ncmd != 2 * LINES || nmark != 3) begin
            $display("FAIL: expected %0d lines in 2 runs (%0d sent, %0d CTRL writes)", 2 * LINES, ncmd, nmark);
            errors = errors + 1;
        end
        for (a = 0; a < LINES && a + LINES < ncmd; a = a + 1)
            if ({cx0[a], cy0[a], cx1[a], cy1[a]} !== {cx0[a+LINES], cy0[a+LINES], cx1[a+LINES], cy1[a+LINES]}) begin
                $display("FAIL: line %0d differs between the runs", a); errors = errors + 1;
            end
        if (run1_end == 0 || run2_end == 0) begin $display("FAIL: a run never finished"); errors = errors + 1; end

        if (text !== {"HELLO FROM THE 6502 GPU SOC", 8'd13, 8'd10,
                      "GPU: 132 LINES, STREAMED", 8'd13, 8'd10,
                      "GPU: 132 LINES, QUEUED", 8'd13, 8'd10, "BYE", 8'd13, 8'd10}) begin
            $display("FAIL: unexpected UART output"); errors = errors + 1;
        end

        // the monitor
        capture;
        wait_vsync;
        $display("VGA: line %0d clocks (expect 800), frame %0d clocks (expect 420000)", h_period, v_period);
        if (h_period != 800 || v_period != 420000 || hs_bad != 0) begin
            $display("FAIL: VGA timing (%0d hsync samples misplaced)", hs_bad); errors = errors + 1;
        end
        for (y = 0; y < 480; y = y + 1)
            for (x = 0; x < 640; x = x + 1) begin
                a = (y >= 40 && y < 440) ? ref_pic[x / 2][(y - 40) / 2] : 0;
                if (screen[x][y] !== a[0]) pix_bad = pix_bad + 1;
                if (screen[x][y] === 1'b1 && x % 2 == 0 && y % 2 == 0) pixels = pixels + 1;
            end
        for (x = 0; x < 320; x = x + 1) for (y = 0; y < 200; y = y + 1) ref_pixels = ref_pixels + ref_pic[x][y];

        f = $fopen("build/screen.pbm", "w");
        $fwrite(f, "P1\n640 480\n");
        for (y = 0; y < 480; y = y + 1) begin
            for (x = 0; x < 640; x = x + 1) $fwrite(f, "%0d", screen[x][y] === 1'b1);
            $fwrite(f, "\n");
        end
        $fclose(f);
        $display("screen: %0d pixels set (reference %0d), %0d screen pixels differ from the reference; saved to build/screen.pbm",
                 pixels, ref_pixels, pix_bad);
        $display("preview (1 char = 16x16 screen pixels):");
        for (y = 0; y < 480; y = y + 16) begin
            for (x = 0; x < 640; x = x + 16) begin
                a = 0;
                for (b = 0; b < 256; b = b + 1) a = a + (screen[x + b % 16][y + b / 16] === 1'b1);
                $write("%s", a ? "#" : ".");
            end
            $write("\n");
        end
        if (pix_bad != 0 || pixels != ref_pixels) begin $display("FAIL: screen differs from the reference"); errors = errors + 1; end

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

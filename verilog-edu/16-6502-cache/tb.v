`default_nettype none
`timescale 1ns/1ps

// The board around the SoC:
//   - the SPI flash chip, holding the firmware (firmware/flash.hex);
//   - a serial terminal on the UART: prints what arrives, types a key when asked;
//   - a VGA monitor: from hsync, vsync and the pixel wire only, it checks the
//     timing and captures one frame -> build/screen.pbm (640x480), and the
//     frame is compared pixel by pixel with the picture in RAM;
//   - bus probes: who owns the bus, and an atomicity check - the video must
//     never get the bus between the read and the writes of an INC/DEC/shift;
//   - cache probes: every byte the cache returns is compared with the flash
//     chip's contents; the three benchmark runs are timed (the firmware marks
//     them by writing CACHE_CTRL).
// Clock: 25.175 MHz (39.72 ns), the VGA pixel clock.
module tb;
    reg  clk = 1'b0, rst = 1'b1, uart_rx = 1'b1;
    wire uart_tx, spi_cs_n, spi_sck, spi_mosi, spi_miso;
    wire vga_hsync, vga_vsync, vga_pixel;

    always #19.861 clk = ~clk;

    soc u_soc (.clk(clk), .rst(rst), .uart_tx(uart_tx), .uart_rx(uart_rx),
               .spi_cs_n(spi_cs_n), .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
               .vga_hsync(vga_hsync), .vga_vsync(vga_vsync), .vga_pixel(vga_pixel));

    spiflash_model #(.INIT_FILE("firmware/flash.hex"))
        u_flash (.cs_n(spi_cs_n), .sck(spi_sck), .mosi(spi_mosi), .miso(spi_miso));

    localparam integer BIT = 16 * 14;                // clocks per UART bit (divisor 14)

    integer errors = 0;

    // ---- terminal: receive from TX -----------------------------------------
    reg [8*128-1:0] text = 0;
    reg [8*5-1:0]   last5 = 0;
    reg             asked = 1'b0;
    integer         b;
    reg [7:0]       ch;
    always begin
        @(negedge uart_tx);
        repeat (BIT / 2) @(posedge clk);             // middle of the start bit
        if (!uart_tx) begin
            for (b = 0; b < 8; b = b + 1) begin
                repeat (BIT) @(posedge clk);
                ch[b] = uart_tx;                     // LSB first
            end
            repeat (BIT) @(posedge clk);             // stop bit
            $write("%c", ch);
            text  = {text[8*127-1:0], ch};
            last5 = {last5[8*4-1:0], ch};
            if (last5 == "KEY: ") asked = 1'b1;
        end
    end

    // ---- terminal: type on RX ------------------------------------------------
    task send(input [7:0] c);
        integer k;
        begin
            uart_rx = 1'b0;  repeat (BIT) @(posedge clk);                   // start
            for (k = 0; k < 8; k = k + 1) begin uart_rx = c[k]; repeat (BIT) @(posedge clk); end
            uart_rx = 1'b1;  repeat (BIT) @(posedge clk);                   // stop
        end
    endtask

    // ---- bus probes ------------------------------------------------------------
    integer clocks = 0, instr = 0, t_cpu = 0, t_dma = 0, t_cpu_blocked = 0;
    integer rmw = 0, rmw_blocked = 0, dma_bytes = 0;
    reg     in_rmw = 1'b0, rmw_was_blocked = 1'b0;
    reg [15:0] last_fetch = 16'hFFFF;
    reg        halted = 1'b0;
    always @(posedge clk) if (!rst && !halted) begin
        clocks = clocks + 1;
        if (u_soc.gnt_cpu) t_cpu = t_cpu + 1;
        if (u_soc.gnt_dma) t_dma = t_dma + 1;
        if (u_soc.cpu_cyc && !u_soc.gnt_cpu) t_cpu_blocked = t_cpu_blocked + 1;
        if (u_soc.dma_ack) dma_bytes = dma_bytes + 1;

        // atomicity: from the RMW read's ACK to the last write's ACK, no DMA transfer
        if (in_rmw && u_soc.dma_cyc) rmw_was_blocked = 1'b1;
        if (in_rmw && u_soc.dma_ack) begin
            $display("FAIL: video took the bus inside a read-modify-write at %h", u_soc.cpu_adr);
            errors = errors + 1;
        end
        if (u_soc.cpu_ack) begin
            if (u_soc.lock && !in_rmw) begin in_rmw = 1'b1; rmw_was_blocked = 1'b0; end
            else if (!u_soc.lock && in_rmw) begin
                in_rmw = 1'b0;
                rmw = rmw + 1;
                if (rmw_was_blocked) rmw_blocked = rmw_blocked + 1;
            end
        end

        if (u_soc.sync && u_soc.cpu_ack) begin                     // an opcode fetch completes
            instr = instr + 1;
            if (u_soc.cpu_adr == last_fetch) halted = 1'b1;       // JMP to itself
            last_fetch = u_soc.cpu_adr;
        end
    end

    // ---- cache probes ------------------------------------------------------------
    integer marks = 0, cache_bad = 0, n_single = 0, t_single = 0, n_fill = 0, t_fill = 0;
    integer mark_t [0:3];
    reg [15:0] fw_hits, fw_misses;                   // what the firmware read
    always @(posedge clk) if (!rst) begin
        if (u_soc.u_cache.reg_req && u_soc.u_cache.wbr_we_i && u_soc.u_cache.wbr_adr_i == 3'd0) begin
            if (marks < 4) mark_t[marks] = clocks;
            marks = marks + 1;
        end
        if (u_soc.u_cache.reg_req && !u_soc.u_cache.wbr_we_i) begin
            if (u_soc.u_cache.wbr_adr_i == 3'd1) fw_hits   = u_soc.u_cache.hits;
            if (u_soc.u_cache.wbr_adr_i == 3'd3) fw_misses = u_soc.u_cache.misses;
        end
        // the right byte, hit or miss?
        if (u_soc.u_cache.wbs_ack_o && !u_soc.we &&
            u_soc.u_cache.wbs_dat_o !== u_flash.mem[u_soc.u_cache.wbs_adr_i]) begin
            if (cache_bad < 3)
                $display("FAIL: cache returned %h for flash %h, the chip has %h", u_soc.u_cache.wbs_dat_o,
                         u_soc.u_cache.wbs_adr_i, u_flash.mem[u_soc.u_cache.wbs_adr_i]);
            cache_bad = cache_bad + 1;
        end
        // time spent waiting for flash: single reads (cache off) and line fills
        if (u_soc.u_cache.state == 2'd1) t_single = t_single + 1;
        if (u_soc.u_cache.state == 2'd2) t_fill   = t_fill + 1;
        if (u_soc.fl_ack && u_soc.u_cache.state == 2'd1) n_single = n_single + 1;
        if (u_soc.fl_ack && u_soc.u_cache.state == 2'd2 && u_soc.u_cache.cnt == 3'd7) n_fill = n_fill + 1;
    end

    // ---- protocol checker on the shared bus -------------------------------------
    // Wishbone's basic rule: once STB is up, the request (ADR, WE, write data)
    // stays exactly as it is until the slave answers with ACK.
    reg        p_pending = 1'b0, p_we;
    reg [15:0] p_adr;
    reg [7:0]  p_dat;
    integer    proto_bad = 0;
    always @(posedge clk) if (!rst) begin
        if (p_pending && (!u_soc.stb || u_soc.adr !== p_adr || u_soc.we !== p_we ||
                          (p_we && u_soc.dat_m2s !== p_dat))) begin
            if (proto_bad < 3)
                $display("FAIL: bus request %h changed before ACK (now stb=%b adr=%h)",
                         p_adr, u_soc.stb, u_soc.adr);
            proto_bad = proto_bad + 1;
        end
        p_pending = u_soc.stb && !u_soc.ack;
        p_adr = u_soc.adr;  p_we = u_soc.we;  p_dat = u_soc.dat_m2s;
    end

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
    integer x, y, a, f, hs_bad = 0, pix_bad = 0, pixels = 0;
    reg [8*29-1:0] counters;

    // wait for the clock on which vsync goes low (own edge detector: vs_prev
    // above is updated by another always block on the same edge - a race)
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
                    if (vga_hsync !== (x < 656 || x >= 752)) hs_bad = hs_bad + 1;  // sync where it belongs?
                    @(posedge clk);
                end
        end
    endtask

    // the picture in RAM, as the firmware drew it
    function ram_pixel(input integer px, input integer py);
        reg [7:0] d;
        begin
            d = u_soc.u_ram.mem[16'hA000 + py * 40 + px / 8];
            ram_pixel = d[7 - px % 8];
        end
    endfunction

    // ---- watchdog -----------------------------------------------------------------
    initial begin
        #(8_000_000 * 39.722);
        $display("\nFAIL: timeout after 8,000,000 clocks (pc stuck? no ACK? text so far above)");
        $display("CPU at %h, cyc %b ack %b; cache state %0d, flash state %0d",
                 u_soc.cpu_adr, u_soc.cpu_cyc, u_soc.cpu_ack, u_soc.u_cache.state, u_soc.u_flash.state);
        $display("bus: gnt cpu %b dma %b, dma cyc %b adr %h; shared adr %h stb %b ack %b; ram ack %b",
                 u_soc.gnt_cpu, u_soc.gnt_dma, u_soc.dma_cyc, u_soc.dma_adr, u_soc.adr, u_soc.stb,
                 u_soc.ack, u_soc.ram_ack);
        $finish;
    end

    // ---- the run ----------------------------------------------------------------
    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(1, tb);
        $dumpvars(1, u_soc);                         // the bus, not the insides
        repeat (4) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        wait (asked);
        repeat (200) @(posedge clk);
        send("A");

        wait (halted);
        repeat (40 * BIT) @(posedge clk);            // let the last characters go out
        $display("");

        // where the bus time went (until the halt)
        $display("%0d clocks, %0d instructions (%0d.%0d clocks each)",
                 clocks, instr, clocks / instr, (clocks * 10 / instr) % 10);
        $display("bus: CPU %0d%%, video %0d%%, idle %0d%%; CPU kept waiting by the video %0d clocks",
                 t_cpu * 100 / clocks, t_dma * 100 / clocks, (clocks - t_cpu - t_dma) * 100 / clocks,
                 t_cpu_blocked);
        $display("video DMA: %0d bytes read; read-modify-writes: %0d, of which %0d made the video wait",
                 dma_bytes, rmw, rmw_blocked);

        if (proto_bad != 0) begin $display("FAIL: %0d bus protocol violations", proto_bad); errors = errors + 1; end
        // the cache
        $display("row table: cache off %0d clocks, cold %0d, warm %0d (%0d.%0dx faster than off)",
                 mark_t[1] - mark_t[0], mark_t[2] - mark_t[1], mark_t[3] - mark_t[2],
                 (mark_t[1] - mark_t[0]) / (mark_t[3] - mark_t[2]),
                 (mark_t[1] - mark_t[0]) * 10 / (mark_t[3] - mark_t[2]) % 10);
        $display("flash: %0d single reads, %0d clocks each; %0d line fills (8-byte bursts), %0d clocks each = %0d per byte",
                 n_single, t_single / n_single, n_fill, t_fill / n_fill, t_fill / n_fill / 8);
        if (t_fill / n_fill > 3 * (t_single / n_single)) begin
            $display("FAIL: a line fill should cost far less than 8 single reads"); errors = errors + 1;
        end
        if (marks != 4 || !(mark_t[3] - mark_t[2] < mark_t[2] - mark_t[1] &&
                            mark_t[2] - mark_t[1] < mark_t[1] - mark_t[0])) begin
            $display("FAIL: expected off > cold > warm"); errors = errors + 1;
        end
        if (cache_bad != 0) begin $display("FAIL: %0d wrong bytes from the cache", cache_bad); errors = errors + 1; end

        if (u_soc.u_video.underrun) begin $display("FAIL: video underrun"); errors = errors + 1; end
        if (rmw == 0) begin $display("FAIL: no read-modify-write seen"); errors = errors + 1; end

        // the text
        $sformat(counters, "CACHE HITS $%h MISSES $%h", fw_hits, fw_misses);
        for (a = 0; a < 29; a = a + 1)               // %h gives lower case; the firmware upper
            if (counters[a*8 +: 8] >= "a" && counters[a*8 +: 8] <= "f")
                counters[a*8 +: 8] = counters[a*8 +: 8] - 8'd32;
        if (text !== {"HELLO FROM THE 6502 SOC", 8'd13, 8'd10,
                      counters, 8'd13, 8'd10,
                      "VIDEO: BORDER AND X ON SCREEN", 8'd13, 8'd10,
                      "PRESS A KEY: ", 8'd13, 8'd10, "GOT A", 8'd13, 8'd10, "BYE", 8'd13, 8'd10}) begin
            $display("FAIL: unexpected UART output"); errors = errors + 1;
        end

        // the monitor
        capture;
        wait_vsync;                                  // one more vsync: frame period measured
        $display("VGA: line %0d clocks (expect 800), frame %0d clocks (expect 420000)", h_period, v_period);
        if (h_period != 800 || v_period != 420000 || hs_bad != 0) begin
            $display("FAIL: VGA timing (%0d hsync samples misplaced)", hs_bad); errors = errors + 1;
        end

        // every screen pixel against RAM: 320x200 doubled, 40 black lines above and below
        for (y = 0; y < 480; y = y + 1)
            for (x = 0; x < 640; x = x + 1) begin
                a = (y >= 40 && y < 440) ? ram_pixel(x / 2, (y - 40) / 2) : 0;
                if (screen[x][y] !== a[0]) pix_bad = pix_bad + 1;
                if (screen[x][y] === 1'b1 && x % 2 == 0 && y % 2 == 0) pixels = pixels + 1;
            end

        f = $fopen("build/screen.pbm", "w");
        $fwrite(f, "P1\n640 480\n");
        for (y = 0; y < 480; y = y + 1) begin
            for (x = 0; x < 640; x = x + 1) $fwrite(f, "%0d", screen[x][y] === 1'b1);
            $fwrite(f, "\n");
        end
        $fclose(f);

        $display("screen: %0d picture pixels set, %0d pixels differ from RAM; saved to build/screen.pbm",
                 pixels, pix_bad);
        $display("preview (1 char = 16x16 screen pixels):");
        for (y = 0; y < 480; y = y + 16) begin
            for (x = 0; x < 640; x = x + 16) begin
                a = 0;
                for (b = 0; b < 256; b = b + 1) a = a + (screen[x + b % 16][y + b / 16] === 1'b1);
                $write("%s", a ? "#" : ".");
            end
            $write("\n");
        end
        // border 2*320 + 2*198 = 1036, X 2*200 = 400, 4 X ends on the border
        if (pixels != 1432) begin $display("FAIL: expected 1432 pixels"); errors = errors + 1; end
        if (pix_bad != 0)   begin $display("FAIL: screen differs from RAM"); errors = errors + 1; end

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

`default_nettype none
`timescale 1ns/1ps

// The board around the dual-core SoC with coherent L1 caches (DCACHE = 0:
// the L1s cache flash only, as in lesson 18 - make nodcache):
//   - the SPI flash chip, holding the firmware (firmware/flash.hex);
//   - a serial terminal on the UART: prints what arrives, types a key when asked;
//   - a VGA monitor: checks the timing and captures one frame ->
//     build/screen.pbm (640x480), compared pixel by pixel with RAM;
//   - bus probes: who owns the bus; atomicity (no other master gets the bus
//     between the read and the writes of a core's INC/DEC/shift/LSR); the
//     Wishbone protocol rule; every byte from the flash cache and from both
//     L1 caches against the chip; COHERENCE: every byte an L1 returns from
//     RAM must be what RAM holds; the four phases timed (writes to `go`).
// The firmware's three counters are checked: the unlocked one must have lost
// updates (that is the point), the INC and spinlock ones must be exact.
// Clock: 25.175 MHz (39.72 ns), the VGA pixel clock.
module tb;
    parameter L1 = 1;
    parameter DCACHE = 1;
    reg  clk = 1'b0, rst = 1'b1, uart_rx = 1'b1;
    wire uart_tx, spi_cs_n, spi_sck, spi_mosi, spi_miso;
    wire vga_hsync, vga_vsync, vga_pixel;

    always #19.861 clk = ~clk;

    soc #(.L1(L1), .DCACHE(DCACHE)) u_soc (.clk(clk), .rst(rst), .uart_tx(uart_tx), .uart_rx(uart_rx),
               .spi_cs_n(spi_cs_n), .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
               .vga_hsync(vga_hsync), .vga_vsync(vga_vsync), .vga_pixel(vga_pixel));

    spiflash_model #(.INIT_FILE("firmware/flash.hex"))
        u_flash (.cs_n(spi_cs_n), .sck(spi_sck), .mosi(spi_mosi), .miso(spi_miso));

    localparam integer BIT = 16 * 14;                // clocks per UART bit (divisor 14)

    integer errors = 0;

    // ---- terminal: receive from TX -----------------------------------------
    reg [8*256-1:0] text = 0;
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
            text  = {text[8*255-1:0], ch};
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
    integer clocks = 0, instr0 = 0, instr1 = 0, local0 = 0, local1 = 0;
    integer t_dma = 0, t_c0 = 0, t_c1 = 0, wait_c0 = 0, wait_c1 = 0;
    integer rmw = 0, rmw_blocked = 0, early1 = 0;
    reg     in_rmw0 = 1'b0, in_rmw1 = 1'b0;
    reg [15:0] last_fetch = 16'hFFFF;
    reg        halted = 1'b0;
    always @(posedge clk) if (!rst && !halted) begin
        clocks = clocks + 1;
        if (u_soc.gnt[0]) t_dma = t_dma + 1;
        if (u_soc.gnt[1]) t_c0  = t_c0 + 1;
        if (u_soc.gnt[2]) t_c1  = t_c1 + 1;
        if (u_soc.c0_cyc && !u_soc.gnt[1]) wait_c0 = wait_c0 + 1;
        if (u_soc.c1_cyc && !u_soc.gnt[2]) wait_c1 = wait_c1 + 1;
        if (u_soc.c0_local) local0 = local0 + 1;
        if (u_soc.c1_local) local1 = local1 + 1;

        // atomicity: inside a core's locked RMW, nobody else completes a transfer
        if ((in_rmw0 && (u_soc.c1_ack || u_soc.dma_ack)) ||
            (in_rmw1 && (u_soc.c0_ack || u_soc.dma_ack))) begin
            $display("FAIL: another master took the bus inside a read-modify-write at %h",
                     in_rmw0 ? u_soc.c0_adr : u_soc.c1_adr);
            errors = errors + 1;
        end
        if ((in_rmw0 && (u_soc.c1_cyc || u_soc.dma_cyc)) || (in_rmw1 && (u_soc.c0_cyc || u_soc.dma_cyc)))
            rmw_blocked = rmw_blocked + 1;
        if (u_soc.c0_ack) begin
            if (u_soc.c0_lock) in_rmw0 = 1'b1;
            else if (in_rmw0) begin in_rmw0 = 1'b0; rmw = rmw + 1; end
        end
        if (u_soc.c1_ack) begin
            if (u_soc.c1_lock) in_rmw1 = 1'b1;
            else if (in_rmw1) begin in_rmw1 = 1'b0; rmw = rmw + 1; end
        end

        // opcode fetches, from the CPU's own side (SYNC, RDY, its address): the bus
        // also carries L1 line fills, which are not instructions
        if (u_soc.u_core0.sync && u_soc.u_core0.rdy) begin
            instr0 = instr0 + 1;
            if (u_soc.u_core0.addr == last_fetch) halted = 1'b1;          // JMP to itself
            last_fetch = u_soc.u_core0.addr;
        end
        if (u_soc.u_core1.sync && u_soc.u_core1.rdy) begin
            instr1 = instr1 + 1;
            if (!u_soc.core1_run) early1 = early1 + 1;              // must be impossible
        end
    end

    // ---- every byte from the flash cache, against the chip --------------------------
    integer cache_bad = 0;
    always @(posedge clk)
        if (!rst && u_soc.u_cache.wbs_ack_o && !u_soc.we &&
            u_soc.u_cache.wbs_dat_o !== u_flash.mem[u_soc.u_cache.wbs_adr_i]) begin
            if (cache_bad < 3)
                $display("FAIL: cache returned %h for flash %h, the chip has %h", u_soc.u_cache.wbs_dat_o,
                         u_soc.u_cache.wbs_adr_i, u_flash.mem[u_soc.u_cache.wbs_adr_i]);
            cache_bad = cache_bad + 1;
        end

    // ---- both L1 caches: every byte against the chip ------------------------------
    // Flash: against the chip. RAM: against the RAM itself - with one allowance:
    // a read that raced with another master's write (RAM changed in the last
    // few clocks) may return the old value; it is ordered before that write.
    // Anything older is a stale copy: a coherence bug.
    localparam integer RACE = 4;
    integer l1_bad = 0, stale = 0, raced = 0;
    integer ram_written [0:65535];                   // clock of the last RAM write per address
    integer w;
    initial for (w = 0; w < 65536; w = w + 1) ram_written[w] = -1000;
    always @(posedge clk)
        if (!rst && u_soc.ram_stb && u_soc.we && !u_soc.ram_ack) ram_written[u_soc.adr] = clocks;

    task check_l1(input ack, input [15:0] adr, input [7:0] dat);
        if (ack) begin
            if (adr >= 16'hC000) begin
                if (dat !== u_flash.mem[adr - 16'hC000]) begin
                    if (l1_bad < 3) $display("FAIL: L1 returned %h for %h, the flash has %h",
                                             dat, adr, u_flash.mem[adr - 16'hC000]);
                    l1_bad = l1_bad + 1;
                end
            end else if (dat !== u_soc.u_ram.mem[adr]) begin
                if (clocks - ram_written[adr] <= RACE) raced = raced + 1;
                else begin
                    if (stale < 3) $display("FAIL: stale copy: L1 returned %h for %h, RAM has had %h for %0d clocks",
                                            dat, adr, u_soc.u_ram.mem[adr], clocks - ram_written[adr]);
                    stale = stale + 1;
                end
            end
        end
    endtask
    always @(posedge clk) if (!rst) begin
        check_l1(u_soc.u_core0.u_l1.ack, u_soc.u_core0.u_l1.adr, u_soc.u_core0.u_l1.dat);
        check_l1(u_soc.u_core1.u_l1.ack, u_soc.u_core1.u_l1.adr, u_soc.u_core1.u_l1.dat);
    end

    // ---- phase timing: core 0 writes `go` ($0408) to start each phase; after the
    //      last one it starts printing ($D200) ---------------------------------------
    integer phase_n = 0, phase_end = 0;
    integer phase_t [0:3];
    always @(posedge clk) if (!rst && u_soc.ack && u_soc.we && u_soc.gnt[1]) begin
        if (u_soc.adr == 16'h0408 && u_soc.dat_m2s != 8'd0 && phase_n < 4) begin   // go = 1..4 (0: setup)
            phase_t[phase_n] = clocks; phase_n = phase_n + 1;
        end
        if (u_soc.adr == 16'hD200 && phase_n == 4 && phase_end == 0) phase_end = clocks;
    end

    // ---- protocol checker on the shared bus -------------------------------------
    // Once STB is up, the request (ADR, WE, write data) stays until ACK.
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
    reg screen [0:639][0:479];
    integer x, y, a, f, hs_bad = 0, pix_bad = 0, pixels = 0;

    task wait_vsync;                                 // the clock vsync goes low
        reg prev;
        begin
            prev = 1'b0;
            while (!(prev && !vga_vsync)) begin prev = vga_vsync; @(posedge clk); end
        end
    endtask

    task capture;                                    // vsync falls at line 490; line 0 is 35 later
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

    function ram_pixel(input integer px, input integer py);
        reg [7:0] d;
        begin
            d = u_soc.u_ram.mem[16'hA000 + py * 40 + px / 8];
            ram_pixel = d[7 - px % 8];
        end
    endfunction

    // the shared counters in RAM, at the addresses fixed in firmware.s
    localparam [15:0] CNT_RACE = 16'h0418, CNT_INC = 16'h0420, CNT_LOCK = 16'h0428;
    function [15:0] ram16(input [15:0] addr);
        ram16 = {u_soc.u_ram.mem[addr + 1], u_soc.u_ram.mem[addr]};
    endfunction

    // ---- watchdog -----------------------------------------------------------------
    initial begin
        #(8_000_000 * 39.722);
        $display("\nFAIL: timeout after 8,000,000 clocks (pc stuck? no ACK? text so far above)");
        $display("core 0 at %h, core 1 at %h; bus gnt %b", u_soc.c0_adr, u_soc.c1_adr, u_soc.gnt);
        $finish;
    end

    // ---- the run ----------------------------------------------------------------
    reg [8*24-1:0] line1, line3;                     // exactly as long as the text
    reg [8*20-1:0] line2;
    integer c_race, c_inc, c_lock;
    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(1, tb);
        $dumpvars(1, u_soc);
        repeat (4) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        wait (asked);
        repeat (200) @(posedge clk);
        send("A");

        wait (halted);
        repeat (40 * BIT) @(posedge clk);
        $display("");

        $display("%0d clocks; core 0: %0d instructions, core 1: %0d", clocks, instr0, instr1);
        $display("bus: core 0 %0d%%, core 1 %0d%%, video %0d%%, idle %0d%%; waiting for the bus: core 0 %0d, core 1 %0d clocks",
                 t_c0 * 100 / clocks, t_c1 * 100 / clocks, t_dma * 100 / clocks,
                 (clocks - t_c0 - t_c1 - t_dma) * 100 / clocks, wait_c0, wait_c1);
        $display("private memory (zero page, stack): core 0 %0d, core 1 %0d accesses - none of them on the bus",
                 local0, local1);
        $display("locked read-modify-writes: %0d; another master had to wait %0d clocks", rmw, rmw_blocked);
        $display("L1 (256 B per core, %s): core 0 %0d hits, %0d misses; core 1 %0d hits, %0d misses",
                 DCACHE ? "RAM + flash, coherent" : "flash only",
                 u_soc.u_core0.u_l1.hits, u_soc.u_core0.u_l1.misses,
                 u_soc.u_core1.u_l1.hits, u_soc.u_core1.u_l1.misses);
        $display("coherence: snoop invalidations core 0 %0d, core 1 %0d; write-through updates core 0 %0d, core 1 %0d; %0d reads raced a write",
                 u_soc.u_core0.u_l1.invalidations, u_soc.u_core1.u_l1.invalidations,
                 u_soc.u_core0.u_l1.write_hits, u_soc.u_core1.u_l1.write_hits, raced);
        $display("L2 (flash cache, 1 KB, shared): %0d hits, %0d misses", u_soc.u_cache.hits, u_soc.u_cache.misses);
        $display("phases (clocks): race %0d, INC %0d, spinlock %0d, draw %0d; all four %0d",
                 phase_t[1] - phase_t[0], phase_t[2] - phase_t[1], phase_t[3] - phase_t[2],
                 phase_end - phase_t[3], phase_end - phase_t[0]);
        if (l1_bad != 0) begin $display("FAIL: %0d wrong bytes from the L1 caches", l1_bad); errors = errors + 1; end
        if (stale != 0)  begin $display("FAIL: %0d stale reads from the L1 caches", stale); errors = errors + 1; end
        if (L1 && u_soc.u_core1.u_l1.hits == 0) begin $display("FAIL: the L1 caches never hit"); errors = errors + 1; end

        // the counters
        c_race = ram16(CNT_RACE);
        c_inc  = u_soc.u_ram.mem[CNT_INC];
        c_lock = ram16(CNT_LOCK);
        $display("counters: no lock %0d (lost %0d of 400), INC %0d of 200, spinlock %0d of 400",
                 c_race, 400 - c_race, c_inc, c_lock);
        if (c_race >= 400) begin $display("FAIL: the unlocked counter lost nothing - no race happened"); errors = errors + 1; end
        if (c_inc  != 200) begin $display("FAIL: INC lost updates: not atomic"); errors = errors + 1; end
        if (c_lock != 400) begin $display("FAIL: the spinlock let updates get lost"); errors = errors + 1; end
        if (instr1 == 0)   begin $display("FAIL: core 1 never ran"); errors = errors + 1; end
        if (early1 != 0)   begin $display("FAIL: core 1 ran %0d instructions before it was released", early1); errors = errors + 1; end

        if (proto_bad != 0) begin $display("FAIL: %0d bus protocol violations", proto_bad); errors = errors + 1; end
        if (cache_bad != 0) begin $display("FAIL: %0d wrong bytes from the cache", cache_bad); errors = errors + 1; end
        if (u_soc.u_video.underrun) begin $display("FAIL: video underrun"); errors = errors + 1; end

        // the text: the counter lines carry the values just read from RAM
        $sformat(line1, "NO LOCK:  $%h OF $0190", c_race[15:0]);
        $sformat(line2, "INC:      $%h OF $C8", c_inc[7:0]);
        $sformat(line3, "SPINLOCK: $%h OF $0190", c_lock[15:0]);
        for (a = 0; a < 24; a = a + 1) begin                // %h is lower case, the firmware upper
            if (line1[a*8 +: 8] >= "a" && line1[a*8 +: 8] <= "f") line1[a*8 +: 8] = line1[a*8 +: 8] - 8'd32;
            if (line3[a*8 +: 8] >= "a" && line3[a*8 +: 8] <= "f") line3[a*8 +: 8] = line3[a*8 +: 8] - 8'd32;
            if (a < 20 && line2[a*8 +: 8] >= "a" && line2[a*8 +: 8] <= "f") line2[a*8 +: 8] = line2[a*8 +: 8] - 8'd32;
        end
        if (text !== {"HELLO FROM THE DUAL 6502 SOC", 8'd13, 8'd10,
                      "CORE 1 RELEASED", 8'd13, 8'd10,
                      line1, 8'd13, 8'd10, line2, 8'd13, 8'd10, line3, 8'd13, 8'd10,
                      "VIDEO: CORE 0 DREW THE BORDER, CORE 1 THE X", 8'd13, 8'd10,
                      "PRESS A KEY: ", 8'd13, 8'd10, "GOT A", 8'd13, 8'd10, "BYE", 8'd13, 8'd10}) begin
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
        // border 2*320 + 2*198 = 1036, X 2*200 = 400, 4 X ends on the border
        if (pixels != 1432) begin $display("FAIL: expected 1432 pixels"); errors = errors + 1; end
        if (pix_bad != 0)   begin $display("FAIL: screen differs from RAM"); errors = errors + 1; end

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

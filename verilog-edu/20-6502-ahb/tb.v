`default_nettype none
`timescale 1ns/1ps

// The board around the AHB/APB SoC:
//   - the SPI flash chip, holding the firmware (firmware/flash.hex);
//   - a serial terminal on the UART: prints what arrives, types a key when asked;
//   - PROTOCOL CHECKERS for the three buses:
//       AHB system bus: the master holds the address phase while HREADY is
//         low, and HWDATA through a stretched write data phase; IDLE gets a
//         zero-wait answer; at most one HSEL;
//       private AHB (cache -> flash): every INCR8 burst is NONSEQ + 7 SEQ at
//         consecutive, line-aligned addresses, never broken off;
//       APB: SETUP comes before ACCESS, and PADDR, PWRITE, PWDATA stay put
//         from SETUP to the end of ACCESS;
//   - every byte the cache returns is compared with the flash chip;
//   - every CPU transfer is timed from its address phase to the end of its
//     data phase, per slave: what each bus costs;
//   - the three benchmark runs are timed (the firmware writes CACHE_CTRL).
// Clock: 25.175 MHz (39.72 ns).
module tb;
    reg  clk = 1'b0, rst = 1'b1, uart_rx = 1'b1;
    wire uart_tx, spi_cs_n, spi_sck, spi_mosi, spi_miso;

    always #19.861 clk = ~clk;

    soc u_soc (.clk(clk), .rst(rst), .uart_tx(uart_tx), .uart_rx(uart_rx),
               .spi_cs_n(spi_cs_n), .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_miso(spi_miso));

    spiflash_model #(.INIT_FILE("firmware/flash.hex"))
        u_flash (.cs_n(spi_cs_n), .sck(spi_sck), .mosi(spi_mosi), .miso(spi_miso));

    localparam integer BIT = 16 * 14;                // clocks per UART bit (divisor 14)
    localparam [1:0] IDLE = 2'b00, NONSEQ = 2'b10, SEQ = 2'b11;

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

    // ---- the CPU's transfers: count, time, check ---------------------------------
    // A transfer starts with an accepted address phase (HTRANS = NONSEQ, HREADY
    // high) and ends when its data phase ends (HREADY high again).
    localparam integer K_RAM = 0, K_HIT = 1, K_MISS = 2, K_APB = 3;
    integer clocks = 0, instr = 0;
    integer n_acc [0:3], t_acc [0:3];
    reg        dp = 1'b0, dp_we, dp_wseen;           // a transfer is in its data phase
    reg [15:0] dp_adr;
    reg [7:0]  dp_wdat;
    integer    dp_kind, dp_t, cache_bad = 0;
    reg        dp_idle = 1'b0;                       // an IDLE is in its data phase
    reg [15:0] last_fetch = 16'hFFFF;
    reg        halted = 1'b0;
    integer    proto_bad = 0;
    reg        a_hold = 1'b0;                        // an address phase is waiting (HREADY low)
    reg [15:0] a_adr;
    reg [1:0]  a_trans;
    reg        a_we;
    initial for (b = 0; b < 4; b = b + 1) begin n_acc[b] = 0; t_acc[b] = 0; end

    task proto_fail(input [8*48-1:0] what);
        begin
            if (proto_bad < 5) $display("FAIL: protocol: %0s at clock %0d", what, clocks);
            proto_bad = proto_bad + 1;
        end
    endtask

    always @(posedge clk) if (!rst && !halted) begin
        clocks = clocks + 1;

        // AHB: one slave selected at most
        if (u_soc.hsel_ram + u_soc.hsel_flash + u_soc.hsel_apb > 1) proto_fail("two HSELs");
        // AHB: an address phase is held while HREADY is low
        if (a_hold && (u_soc.htrans !== a_trans || u_soc.haddr !== a_adr || u_soc.hwrite !== a_we))
            proto_fail("address phase changed while HREADY low");
        a_hold = u_soc.htrans[1] && !u_soc.hready;
        a_trans = u_soc.htrans; a_adr = u_soc.haddr; a_we = u_soc.hwrite;
        // AHB: a stretched write data phase keeps HWDATA
        if (dp && dp_we && dp_wseen && u_soc.hwdata !== dp_wdat) proto_fail("HWDATA changed in the data phase");
        if (dp && dp_we && !dp_wseen) begin dp_wdat = u_soc.hwdata; dp_wseen = 1'b1; end
        // AHB: an IDLE transfer gets a zero-wait answer
        if (dp_idle && !u_soc.hready) proto_fail("wait state for an IDLE transfer");

        if (dp) dp_t = dp_t + 1;
        if (dp && u_soc.u_cache.busy) dp_kind = K_MISS;
        if (u_soc.hready) begin
            if (dp) begin                                        // a data phase ends
                n_acc[dp_kind] = n_acc[dp_kind] + 1;
                t_acc[dp_kind] = t_acc[dp_kind] + dp_t;
                if ((dp_kind == K_HIT || dp_kind == K_MISS) && !dp_we &&
                    u_soc.u_cache.enable && u_soc.hrdata !== u_flash.mem[dp_adr - 16'hC000]) begin
                    if (cache_bad < 3) $display("FAIL: cache returned %h for %h, the chip has %h",
                                                u_soc.hrdata, dp_adr, u_flash.mem[dp_adr - 16'hC000]);
                    cache_bad = cache_bad + 1;
                end
                if ((dp_kind == K_HIT || dp_kind == K_MISS) && !dp_we && !u_soc.u_cache.enable &&
                    u_soc.hrdata !== u_flash.mem[dp_adr - 16'hC000]) begin
                    if (cache_bad < 3) $display("FAIL: uncached flash read %h gave %h", dp_adr, u_soc.hrdata);
                    cache_bad = cache_bad + 1;
                end
            end
            dp      = u_soc.htrans[1];                           // the next data phase
            dp_idle = !u_soc.htrans[1];
            dp_we   = u_soc.hwrite;
            dp_adr  = u_soc.haddr;
            dp_wseen = 1'b0;
            dp_t    = 1;                                         // its address phase
            dp_kind = u_soc.hsel_apb ? K_APB : u_soc.hsel_flash ? K_HIT : K_RAM;
        end

        if (u_soc.sync && u_soc.rdy) begin                       // an opcode fetch completes
            instr = instr + 1;
            if (u_soc.haddr == last_fetch) halted = 1'b1;        // JMP to itself
            last_fetch = u_soc.haddr;
        end
    end

    // ---- private AHB: cache -> flash, bursts ---------------------------------------
    integer beat = 0, bursts = 0, singles = 0, t_burst = 0, t_single = 0;
    reg [13:0] f_last;
    reg        f_inburst = 1'b0, f_single = 1'b0;
    always @(posedge clk) if (!rst) begin
        if (f_inburst || f_single) begin
            if (f_inburst) t_burst = t_burst + 1; else t_single = t_single + 1;
        end
        if (u_soc.f_hready && u_soc.f_htrans[1]) begin            // an address phase accepted
            if (u_soc.f_htrans == NONSEQ) begin
                if (f_inburst) proto_fail("INCR8 burst broken off");
                if (u_soc.f_hburst == 3'b101) begin
                    if (u_soc.f_haddr[2:0] != 3'd0) proto_fail("burst not line-aligned");
                    f_inburst = 1'b1; beat = 1; bursts = bursts + 1;
                end else begin f_single = 1'b1; singles = singles + 1; end
            end else begin                                      // SEQ
                if (!f_inburst || u_soc.f_haddr != f_last + 14'd1) proto_fail("SEQ out of place");
                beat = beat + 1;
            end
            f_last = u_soc.f_haddr;
        end else if (u_soc.f_hready && f_inburst && beat < 8 && u_soc.u_cache.mdata)
            proto_fail("IDLE inside an INCR8 burst");
        if (!u_soc.u_cache.busy) begin
            if (f_inburst && beat != 8) proto_fail("burst of the wrong length");
            f_inburst = 1'b0; f_single = 1'b0;
        end
    end

    // ---- APB ---------------------------------------------------------------------------
    reg        p_setup = 1'b0;
    reg [11:0] p_adr;
    reg        p_we;
    reg [7:0]  p_dat;
    integer    apb_n = 0;
    wire       psel = u_soc.u_apb.active;           // PSEL of whichever peripheral (or none)
    always @(posedge clk) if (!rst) begin
        if (u_soc.penable && !psel) proto_fail("PENABLE without PSEL");
        if (u_soc.penable && (u_soc.paddr !== p_adr || u_soc.pwrite !== p_we ||
                              (p_we && u_soc.pwdata !== p_dat)))
            proto_fail("APB signals changed between SETUP and ACCESS");
        if (u_soc.penable && !p_setup) proto_fail("ACCESS without SETUP");
        if (psel && !u_soc.penable) begin
            p_setup = 1'b1; p_adr = u_soc.paddr; p_we = u_soc.pwrite; p_dat = u_soc.pwdata;
            apb_n = apb_n + 1;
        end else if (!psel) p_setup = 1'b0;
    end

    // ---- cache: the benchmark marks and the counters the firmware read -------------
    integer marks = 0;
    integer mark_t [0:3];
    reg [15:0] fw_hits, fw_misses;
    always @(posedge clk) if (!rst) begin
        if (u_soc.psel_cache && u_soc.penable) begin
            if (u_soc.pwrite && u_soc.paddr[2:0] == 3'd0) begin
                if (marks < 4) mark_t[marks] = clocks;
                marks = marks + 1;
            end
            if (!u_soc.pwrite && u_soc.paddr[2:0] == 3'd1) fw_hits   = u_soc.u_cache.hits;
            if (!u_soc.pwrite && u_soc.paddr[2:0] == 3'd3) fw_misses = u_soc.u_cache.misses;
        end
    end

    // ---- watchdog -----------------------------------------------------------------
    initial begin
        #(4_000_000 * 39.722);
        $display("\nFAIL: timeout after 4,000,000 clocks (pc stuck? no HREADY? text so far above)");
        $display("CPU at %h, htrans %b hready %b; cache busy %b, flash state %0d, bridge state %0d",
                 u_soc.haddr, u_soc.htrans, u_soc.hready, u_soc.u_cache.busy,
                 u_soc.u_flash.state, u_soc.u_apb.state);
        $finish;
    end

    // ---- the run ----------------------------------------------------------------
    reg [8*29-1:0] counters;
    integer a;
    initial begin
        $dumpfile("build/wave.vcd");
        $dumpvars(1, tb);
        $dumpvars(1, u_soc);                         // the buses, not the insides
        repeat (4) @(posedge clk);
        @(negedge clk) rst = 1'b0;

        wait (asked);
        repeat (200) @(posedge clk);
        send("A");

        wait (halted);
        repeat (40 * BIT) @(posedge clk);            // let the last characters go out
        $display("");

        $display("%0d clocks, %0d instructions (%0d.%0d clocks each)",
                 clocks, instr, clocks / instr, (clocks * 10 / instr) % 10);
        $display("CPU transfers, clocks each (address phase + data phase):");
        $display("  RAM          %6d transfers, %0d.%0d clocks", n_acc[K_RAM],
                 t_acc[K_RAM] / n_acc[K_RAM], t_acc[K_RAM] * 10 / n_acc[K_RAM] % 10);
        $display("  flash, hit   %6d transfers, %0d.%0d clocks", n_acc[K_HIT],
                 t_acc[K_HIT] / n_acc[K_HIT], t_acc[K_HIT] * 10 / n_acc[K_HIT] % 10);
        $display("  flash, wait  %6d transfers, %0d clocks (a miss, or the cache off)", n_acc[K_MISS],
                 t_acc[K_MISS] / n_acc[K_MISS]);
        $display("  APB          %6d transfers, %0d.%0d clocks", n_acc[K_APB],
                 t_acc[K_APB] / n_acc[K_APB], t_acc[K_APB] * 10 / n_acc[K_APB] % 10);
        $display("flash bus: %0d single reads, %0d clocks each; %0d INCR8 bursts, %0d clocks each = %0d per byte",
                 singles, t_single / singles, bursts, t_burst / bursts, t_burst / bursts / 8);
        $display("row table: cache off %0d clocks, cold %0d, warm %0d (%0d.%0dx faster than off)",
                 mark_t[1] - mark_t[0], mark_t[2] - mark_t[1], mark_t[3] - mark_t[2],
                 (mark_t[1] - mark_t[0]) / (mark_t[3] - mark_t[2]),
                 (mark_t[1] - mark_t[0]) * 10 / (mark_t[3] - mark_t[2]) % 10);

        if (t_acc[K_RAM] != 2 * n_acc[K_RAM] || t_acc[K_HIT] != 2 * n_acc[K_HIT]) begin
            $display("FAIL: RAM and cache hits should take exactly 2 clocks"); errors = errors + 1;
        end
        if (t_acc[K_APB] != 4 * n_acc[K_APB] || apb_n != n_acc[K_APB]) begin
            $display("FAIL: an APB access should take 4 clocks (%0d APB transfers seen)", apb_n);
            errors = errors + 1;
        end
        if (marks != 4 || !(mark_t[3] - mark_t[2] < mark_t[2] - mark_t[1] &&
                            mark_t[2] - mark_t[1] < mark_t[1] - mark_t[0])) begin
            $display("FAIL: expected off > cold > warm"); errors = errors + 1;
        end
        if (bursts == 0 || t_burst / bursts > 3 * (t_single / singles)) begin
            $display("FAIL: a burst should cost far less than 8 single reads"); errors = errors + 1;
        end
        if (cache_bad != 0) begin $display("FAIL: %0d wrong bytes from flash", cache_bad); errors = errors + 1; end
        if (proto_bad != 0) begin $display("FAIL: %0d protocol violations", proto_bad); errors = errors + 1; end

        $sformat(counters, "CACHE HITS $%h MISSES $%h", fw_hits, fw_misses);
        for (a = 0; a < 29; a = a + 1)               // %h gives lower case; the firmware upper
            if (counters[a*8 +: 8] >= "a" && counters[a*8 +: 8] <= "f")
                counters[a*8 +: 8] = counters[a*8 +: 8] - 8'd32;
        if (text !== {"HELLO FROM THE 6502 ON AHB", 8'd13, 8'd10,
                      counters, 8'd13, 8'd10,
                      "PRESS A KEY: ", 8'd13, 8'd10, "GOT A", 8'd13, 8'd10, "BYE", 8'd13, 8'd10}) begin
            $display("FAIL: unexpected UART output"); errors = errors + 1;
        end

        if (errors == 0) $display("PASS"); else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule

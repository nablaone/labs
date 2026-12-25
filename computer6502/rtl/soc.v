`default_nettype none
`timescale 1ns/1ps

// The computer: two 6502 cores on one Wishbone bus.
//
//  +--------------+
//  | core 0       |                                 +--> SDRAM  $0200-$EFFF
//  |              |--+   +---------+    +--------+  +--> UART   $F000  --irq--+
//  +--------------+  +-->|         |    | inter- |--+--> GPU    $F100  --> display
//        ^               | arbiter |--->| con    |  +--> TIMER  $F200  --irq--+
//  +--------------+  +-->|         |    +--------+  +--> SYSCTL $F300         |
//  | core 1       |--+   +---------+                +--> ROM    $F800-$FFFF   |
//  |              |                                +--> INTC   $F400 <------+
//  |              |                                +--> SPI    $F500  --> SD card
//  +--------------+          INTC --> an interrupt line to each core
//
// Each core has its own zero page and stack (512 bytes, inside cpu6502_wb).
module soc (
    input  wire       clk,
    input  wire       rst_i,
    input  wire       vid_rst,         // power-on: only for the picture and the SDRAM.
                                       // A CPU reset must not stop the monitor's signal
                                       // or the memory's refresh
    output wire       uart_tx,
    input  wire       uart_rx,
    output wire       vid_hsync,
    output wire       vid_vsync,
    output wire       vid_de,
    output wire [7:0] vid_pixel,       // 3 bits red, 3 green, 2 blue
    output wire       sd_sck,          // the SD card, SPI mode
    output wire       sd_mosi,
    input  wire       sd_miso,
    output wire       sd_cs_n,
    output wire        dram_cke, dram_cs_n, dram_ras_n, dram_cas_n, dram_we_n,
    output wire [1:0]  dram_ba,
    output wire [10:0] dram_a,
    output wire [3:0]  dram_dqm,
    output wire [31:0] dram_dq_o,
    output wire        dram_dq_oe,
    input  wire [31:0] dram_dq_i,
    output wire       core1_run,
    output wire [3:0] leds
);
    // ---- reset: from outside, or asked for by the software (16 clocks) ----
    wire      reset_req;
    reg [3:0] rst_cnt;
    initial   rst_cnt = 4'd15;
    always @(posedge clk)
        if (rst_i || reset_req)   rst_cnt <= 4'd15;
        else if (rst_cnt != 4'd0) rst_cnt <= rst_cnt - 4'd1;
    wire rst = (rst_cnt != 4'd0);

    // ---- masters ----
    wire        c0_cyc, c0_stb, c0_we, c0_ack, c0_sync, c0_lock, c0_local;
    wire        c1_cyc, c1_stb, c1_we, c1_ack, c1_sync, c1_lock, c1_local;
    wire [15:0] c0_adr, c1_adr;
    wire [7:0]  c0_dat, c1_dat;
    wire        uart_irq, tim_irq;
    wire [1:0]  irq;

    // Stopping core 1 can't cut one of its bus accesses in half: the write to the
    // CORES register that stops it has the bus to itself.
    wire c1_rst = rst || !core1_run;

    // ---- the shared bus (after the arbiter) ----
    wire        cyc, stb, we, ack, no_ack;
    wire [2:0]  gnt;
    wire [15:0] adr;
    wire [7:0]  dat_m2s, dat_s2m;

    // ---- slaves ----
    wire       ram_stb, rom_stb, uart_stb, gpu_stb, tim_stb, sys_stb, int_stb, spi_stb;
    wire [7:0] ram_dat, rom_dat, uart_dat, gpu_dat, tim_dat, sys_dat, int_dat, spi_dat;
    wire       ram_ack, rom_ack, uart_ack, gpu_ack, tim_ack, sys_ack, int_ack, spi_ack;

    cpu6502_wb #(.CORE_ID(8'd0)) u_core0 (.clk(clk), .rst(rst), .irq(irq[0]), .nmi(1'b0),
        .wb_cyc_o(c0_cyc), .wb_stb_o(c0_stb), .wb_we_o(c0_we), .wb_adr_o(c0_adr),
        .wb_dat_o(c0_dat), .wb_dat_i(dat_s2m), .wb_ack_i(c0_ack),
        .bus_write_i(cyc && we && ack), .bus_adr_i(adr),
        .sync(c0_sync), .lock(c0_lock), .local_ack(c0_local));

    cpu6502_wb #(.CORE_ID(8'd1)) u_core1 (.clk(clk), .rst(c1_rst), .irq(irq[1]), .nmi(1'b0),
        .wb_cyc_o(c1_cyc), .wb_stb_o(c1_stb), .wb_we_o(c1_we), .wb_adr_o(c1_adr),
        .wb_dat_o(c1_dat), .wb_dat_i(dat_s2m), .wb_ack_i(c1_ack),
        .bus_write_i(cyc && we && ack), .bus_adr_i(adr),
        .sync(c1_sync), .lock(c1_lock), .local_ack(c1_local));

    // The arbiter's first port isn't used. A DMA controller there would go through the cache,
    // so the CPUs would always see what it wrote.
    wb_arbiter u_arb (.clk(clk), .rst(rst),
        .m0_cyc(1'b0), .m0_stb(1'b0), .m0_we(1'b0), .m0_adr(16'd0), .m0_dat(8'd0), .m0_ack(no_ack),
        .m1_cyc(c0_cyc), .m1_stb(c0_stb), .m1_we(c0_we), .m1_adr(c0_adr), .m1_dat(c0_dat), .m1_ack(c0_ack),
        .m2_cyc(c1_cyc), .m2_stb(c1_stb), .m2_we(c1_we), .m2_adr(c1_adr), .m2_dat(c1_dat), .m2_ack(c1_ack),
        .s_cyc(cyc), .s_stb(stb), .s_we(we), .s_adr(adr), .s_dat(dat_m2s), .s_ack(ack), .gnt(gnt));

    wb_intercon u_bus (.clk(clk), .m_cyc(cyc), .m_stb(stb), .m_adr(adr),
        .m_dat_o(dat_s2m), .m_ack(ack),
        .ram_stb(ram_stb), .rom_stb(rom_stb), .uart_stb(uart_stb), .gpu_stb(gpu_stb),
        .tim_stb(tim_stb), .sys_stb(sys_stb), .int_stb(int_stb), .spi_stb(spi_stb),
        .ram_dat(ram_dat), .ram_ack(ram_ack), .rom_dat(rom_dat), .rom_ack(rom_ack),
        .uart_dat(uart_dat), .uart_ack(uart_ack), .gpu_dat(gpu_dat), .gpu_ack(gpu_ack),
        .tim_dat(tim_dat), .tim_ack(tim_ack), .sys_dat(sys_dat), .sys_ack(sys_ack),
        .int_dat(int_dat), .int_ack(int_ack), .spi_dat(spi_dat), .spi_ack(spi_ack));

    // ---- the SDRAM and its users ----
    wire        cpu_req, cpu_ack, cpu_valid, draw_req, draw_ack, scan_req, scan_ack, scan_valid;
    wire [22:0] draw_adr, scan_adr, ram_adr;
    wire [7:0]  draw_d, ram_d;
    wire [31:0] ram_q;
    wire [4:0]  ram_len;
    wire        ram_ready, ram_start, ram_we, ram_valid;

    wb_cache u_cache (.clk(clk), .por(vid_rst), .wb_stb_i(ram_stb), .wb_we_i(we),
        .wb_adr_i({7'd0, adr}), .wb_dat_i(dat_m2s), .wb_dat_o(ram_dat), .wb_ack_o(ram_ack),
        .ram_req(cpu_req), .ram_ack(cpu_ack), .ram_q(ram_q), .ram_valid(cpu_valid));

    sdram_ports u_ports (.clk(clk), .por(vid_rst),
        .scan_req(scan_req), .scan_adr(scan_adr), .scan_ack(scan_ack), .scan_valid(scan_valid),
        .cpu_req(cpu_req), .cpu_we(we), .cpu_adr({7'd0, adr}), .cpu_d(dat_m2s),
        .cpu_ack(cpu_ack), .cpu_valid(cpu_valid),
        .draw_req(draw_req), .draw_adr(draw_adr), .draw_d(draw_d), .draw_ack(draw_ack),
        .ready(ram_ready), .start(ram_start), .we(ram_we), .adr(ram_adr), .d(ram_d),
        .len(ram_len), .valid(ram_valid));

    sdram u_dram (.clk(clk), .por(vid_rst), .ready(ram_ready), .start(ram_start), .we(ram_we),
        .adr(ram_adr), .d(ram_d), .len(ram_len), .q(ram_q), .valid(ram_valid),
        .sd_cke(dram_cke), .sd_cs_n(dram_cs_n), .sd_ras_n(dram_ras_n), .sd_cas_n(dram_cas_n),
        .sd_we_n(dram_we_n), .sd_ba(dram_ba), .sd_a(dram_a), .sd_dqm(dram_dqm),
        .sd_dq_o(dram_dq_o), .sd_dq_oe(dram_dq_oe), .sd_dq_i(dram_dq_i));

    wb_rom u_rom (.clk(clk), .wb_stb_i(rom_stb), .wb_adr_i(adr[10:0]),
        .wb_dat_o(rom_dat), .wb_ack_o(rom_ack));

    wb_uart16550 u_uart (.clk(clk), .rst(rst), .wb_stb_i(uart_stb), .wb_we_i(we),
        .wb_adr_i(adr[2:0]), .wb_dat_i(dat_m2s), .wb_dat_o(uart_dat),
        .wb_ack_o(uart_ack), .tx(uart_tx), .rx(uart_rx), .irq(uart_irq));

    wb_gpu u_gpu (.clk(clk), .rst(rst), .vid_rst(vid_rst), .wb_stb_i(gpu_stb), .wb_we_i(we),
        .wb_adr_i(adr[3:0]), .wb_dat_i(dat_m2s), .wb_dat_o(gpu_dat), .wb_ack_o(gpu_ack),
        .draw_req(draw_req), .draw_adr(draw_adr), .draw_d(draw_d), .draw_ack(draw_ack),
        .scan_req(scan_req), .scan_adr(scan_adr), .scan_ack(scan_ack), .scan_valid(scan_valid),
        .scan_q(ram_q),
        .vid_hsync(vid_hsync), .vid_vsync(vid_vsync), .vid_de(vid_de), .vid_pixel(vid_pixel));

    wb_timer u_tim (.clk(clk), .rst(rst), .wb_stb_i(tim_stb), .wb_we_i(we), .wb_adr_i(adr[3:0]),
        .wb_dat_i(dat_m2s), .wb_dat_o(tim_dat), .wb_ack_o(tim_ack), .irq(tim_irq));

    wb_sysctl u_sys (.clk(clk), .rst(rst), .wb_stb_i(sys_stb), .wb_we_i(we), .wb_adr_i(adr[2:0]),
        .wb_dat_i(dat_m2s), .wb_dat_o(sys_dat), .wb_ack_o(sys_ack),
        .core1_run(core1_run), .leds(leds), .reset_req(reset_req));

    wb_intc u_int (.clk(clk), .rst(rst), .wb_stb_i(int_stb), .wb_we_i(we), .wb_adr_i(adr[2:0]),
        .wb_dat_i(dat_m2s), .wb_dat_o(int_dat), .wb_ack_o(int_ack),
        .uart_irq(uart_irq), .tim_irq(tim_irq), .irq(irq));

    wb_spi u_spi (.clk(clk), .rst(rst), .wb_stb_i(spi_stb), .wb_we_i(we), .wb_adr_i(adr[0]),
        .wb_dat_i(dat_m2s), .wb_dat_o(spi_dat), .wb_ack_o(spi_ack),
        .sck(sd_sck), .mosi(sd_mosi), .miso(sd_miso), .cs_n(sd_cs_n));

    wire unused = &{1'b0, c0_sync, c0_lock, c0_local, c1_sync, c1_lock, c1_local, gnt, no_ack};
endmodule

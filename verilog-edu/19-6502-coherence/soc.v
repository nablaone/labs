`default_nettype none
`timescale 1ns/1ps

// The SoC: two 6502 cores and the video DMA share one Wishbone bus. Each core
// has its own L1 cache for shared RAM and flash, kept coherent by snooping the
// bus; the shared flash cache behind the bus is the level 2.
//
//  +--------------+
//  | core 0       |  private: zero page,
//  | 6502 + 512 B |  stack; L1 cache 256 B
//  | + L1 256 B   |
//  +------+-------+
//         |              +---------+  shared  +--------+--> RAM      $0000-$BFFF
//  +------+-------+      |         |   bus    |        +--> CACHE --> SPI FLASH
//  | core 1       |----->| arbiter |--------->| inter- +--> UART     $D200  (irq -> core 0)
//  | 6502 + 512 B |      |         |          | con    +--> VIDEO    $D400
//  | + L1 256 B   |      |         |          |        |
//  +--------------+  +-->|         |          |        +--> CACHE    $D500  (registers)
//                    |   +---------+          +--------+--> SYSCTL   $D600  (core 1 run)
//  +--------------+  |
//  | VIDEO DMA    |--+ ---> hsync, vsync, pixel
//  +--------------+
//
// Core 1 is held in reset until core 0 sets SYSCTL bit 1.
module soc #(
    parameter L1     = 1,              // 0: cores without their L1 caches (lesson 17)
    parameter DCACHE = 1               // 0: the L1s cache flash only (lesson 18)
) (
    input  wire        clk,
    input  wire        rst,
    // UART
    output wire        uart_tx,
    input  wire        uart_rx,
    // SPI flash
    output wire        spi_cs_n,
    output wire        spi_sck,
    output wire        spi_mosi,
    input  wire        spi_miso,
    // VGA
    output wire        vga_hsync,
    output wire        vga_vsync,
    output wire        vga_pixel
);
    // ---- masters ----
    wire        c0_cyc, c0_stb, c0_we, c0_ack, c0_sync, c0_lock, c0_local, c0_l1;
    wire        c1_cyc, c1_stb, c1_we, c1_ack, c1_sync, c1_lock, c1_local, c1_l1;
    wire [15:0] c0_adr, c1_adr;
    wire [7:0]  c0_dat, c1_dat;
    wire        dma_cyc, dma_stb, dma_we, dma_ack;
    wire [15:0] dma_adr;
    wire        uart_irq, core1_run;

    // ---- the shared bus (after the arbiter) ----
    wire        cyc, stb, we, ack;
    wire [2:0]  gnt;
    wire [15:0] adr;
    wire [7:0]  dat_m2s, dat_s2m;

    // ---- slaves ----
    wire       ram_stb, flash_stb, uart_stb, video_stb, cache_stb, sys_stb;
    wire [7:0] ram_dat, flash_dat, uart_dat, video_dat, cache_dat, sys_dat;
    wire       ram_ack, flash_ack, uart_ack, video_ack, cache_ack, sys_ack;

    // ---- private bus: cache -> flash controller ----
    wire        fl_cyc, fl_stb, fl_ack;
    wire [13:0] fl_adr;
    wire [2:0]  fl_cti;
    wire [7:0]  fl_dat;

    cpu6502_wb #(.CORE_ID(8'd0), .L1(L1), .DCACHE(DCACHE)) u_core0 (.clk(clk), .rst(rst), .irq(uart_irq), .nmi(1'b0),
        .bus_wr_done(ack && we), .bus_adr(adr),
        .wb_cyc_o(c0_cyc), .wb_stb_o(c0_stb), .wb_we_o(c0_we), .wb_adr_o(c0_adr),
        .wb_dat_o(c0_dat), .wb_dat_i(dat_s2m), .wb_ack_i(c0_ack),
        .sync(c0_sync), .lock(c0_lock), .local_ack(c0_local), .l1_ack(c0_l1));

    cpu6502_wb #(.CORE_ID(8'd1), .L1(L1), .DCACHE(DCACHE)) u_core1 (.clk(clk), .rst(rst || !core1_run), .irq(1'b0), .nmi(1'b0),
        .bus_wr_done(ack && we), .bus_adr(adr),
        .wb_cyc_o(c1_cyc), .wb_stb_o(c1_stb), .wb_we_o(c1_we), .wb_adr_o(c1_adr),
        .wb_dat_o(c1_dat), .wb_dat_i(dat_s2m), .wb_ack_i(c1_ack),
        .sync(c1_sync), .lock(c1_lock), .local_ack(c1_local), .l1_ack(c1_l1));

    wb_arbiter u_arb (.clk(clk), .rst(rst),
        .m0_cyc(dma_cyc), .m0_stb(dma_stb), .m0_we(dma_we), .m0_adr(dma_adr), .m0_dat(8'h00), .m0_ack(dma_ack),
        .m1_cyc(c0_cyc),  .m1_stb(c0_stb),  .m1_we(c0_we),  .m1_adr(c0_adr),  .m1_dat(c0_dat), .m1_ack(c0_ack),
        .m2_cyc(c1_cyc),  .m2_stb(c1_stb),  .m2_we(c1_we),  .m2_adr(c1_adr),  .m2_dat(c1_dat), .m2_ack(c1_ack),
        .s_cyc(cyc), .s_stb(stb), .s_we(we), .s_adr(adr), .s_dat(dat_m2s), .s_ack(ack), .gnt(gnt));

    wb_intercon u_bus (.clk(clk), .m_cyc(cyc), .m_stb(stb), .m_adr(adr),
                       .m_dat_o(dat_s2m), .m_ack(ack),
                       .ram_stb(ram_stb), .flash_stb(flash_stb), .uart_stb(uart_stb),
                       .video_stb(video_stb), .cache_stb(cache_stb), .sys_stb(sys_stb),
                       .ram_dat(ram_dat), .ram_ack(ram_ack), .flash_dat(flash_dat),
                       .flash_ack(flash_ack), .uart_dat(uart_dat), .uart_ack(uart_ack),
                       .video_dat(video_dat), .video_ack(video_ack),
                       .cache_dat(cache_dat), .cache_ack(cache_ack),
                       .sys_dat(sys_dat), .sys_ack(sys_ack));

    wb_ram u_ram (.clk(clk), .wb_stb_i(ram_stb), .wb_we_i(we), .wb_adr_i(adr),
                  .wb_dat_i(dat_m2s), .wb_dat_o(ram_dat), .wb_ack_o(ram_ack));

    wb_cache u_cache (.clk(clk), .rst(rst),
                      .wbs_stb_i(flash_stb), .wbs_we_i(we), .wbs_adr_i(adr[13:0]),
                      .wbs_dat_o(flash_dat), .wbs_ack_o(flash_ack),
                      .wbr_stb_i(cache_stb), .wbr_we_i(we), .wbr_adr_i(adr[2:0]),
                      .wbr_dat_i(dat_m2s), .wbr_dat_o(cache_dat), .wbr_ack_o(cache_ack),
                      .wbm_cyc_o(fl_cyc), .wbm_stb_o(fl_stb), .wbm_adr_o(fl_adr),
                      .wbm_cti_o(fl_cti), .wbm_dat_i(fl_dat), .wbm_ack_i(fl_ack));

    wb_spiflash u_flash (.clk(clk), .rst(rst), .wb_cyc_i(fl_cyc), .wb_stb_i(fl_stb),
                         .wb_we_i(1'b0), .wb_adr_i(fl_adr), .wb_cti_i(fl_cti),
                         .wb_dat_o(fl_dat), .wb_ack_o(fl_ack),
                         .spi_cs_n(spi_cs_n), .spi_sck(spi_sck), .spi_mosi(spi_mosi),
                         .spi_miso(spi_miso));

    wb_uart16550 u_uart (.clk(clk), .rst(rst), .wb_stb_i(uart_stb), .wb_we_i(we),
                         .wb_adr_i(adr[2:0]), .wb_dat_i(dat_m2s), .wb_dat_o(uart_dat),
                         .wb_ack_o(uart_ack), .tx(uart_tx), .rx(uart_rx), .irq(uart_irq));

    wb_video u_video (.clk(clk), .rst(rst),
                      .wbs_stb_i(video_stb), .wbs_we_i(we), .wbs_adr_i(adr[2:0]),
                      .wbs_dat_i(dat_m2s), .wbs_dat_o(video_dat), .wbs_ack_o(video_ack),
                      .wbm_cyc_o(dma_cyc), .wbm_stb_o(dma_stb), .wbm_we_o(dma_we),
                      .wbm_adr_o(dma_adr), .wbm_dat_i(dat_s2m), .wbm_ack_i(dma_ack),
                      .vga_hsync(vga_hsync), .vga_vsync(vga_vsync), .vga_pixel(vga_pixel));

    wb_sysctl u_sys (.clk(clk), .rst(rst), .wb_stb_i(sys_stb), .wb_we_i(we), .wb_adr_i(adr[2:0]),
                     .wb_dat_i(dat_m2s), .wb_dat_o(sys_dat), .wb_ack_o(sys_ack),
                     .core1_run(core1_run));

    wire unused = &{1'b0, c0_sync, c0_lock, c0_local, c0_l1, c1_sync, c1_lock, c1_local, c1_l1, gnt};
endmodule

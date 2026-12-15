`default_nettype none
`timescale 1ns/1ps

// The SoC: two Wishbone masters - the 6502 and the video DMA - share one bus.
// The CPU runs its code straight from the SPI flash, through a cache.
//
//  +------+   CPU                                     +-------+
//  | 6502 |--------+                         +------->|  RAM  |  $0000-$BFFF
//  +------+        |   +---------+  shared   |        +-------+  (screen in it)
//                  +-->|         |   bus   +-+-----+  +-------+   +-------+
//                      | arbiter |-------->| inter-|->| CACHE |-->| FLASH |---> SPI pins
//                  +-->|         |         | con   |  +-------+   +-------+
//  +-------+  DMA  |   +---------+         +-+---+-+  +-------+
//  | VIDEO |-------+                         |   +--->| UART  |---> tx, rx; irq -> 6502
//  |       |<--------------------------------+        +-------+
//  +-------+   registers ($D400): the video is a slave too
//      |
//      +---> hsync, vsync, pixel (VGA)
//
// System clock: 25.175 MHz, the VGA pixel clock (one clock domain for all).
module soc (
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
    wire        cpu_cyc, cpu_stb, cpu_we, cpu_ack, sync, lock;
    wire [15:0] cpu_adr;
    wire [7:0]  cpu_dat;
    wire        dma_cyc, dma_stb, dma_we, dma_ack;
    wire [15:0] dma_adr;
    wire        uart_irq;

    // ---- the shared bus (after the arbiter) ----
    wire        cyc, stb, we, ack, gnt_dma, gnt_cpu;
    wire [15:0] adr;
    wire [7:0]  dat_m2s, dat_s2m;

    // ---- slaves ----
    wire       ram_stb, flash_stb, uart_stb, video_stb, cache_stb;
    wire [7:0] ram_dat, flash_dat, uart_dat, video_dat, cache_dat;
    wire       ram_ack, flash_ack, uart_ack, video_ack, cache_ack;

    // ---- private bus: cache -> flash controller ----
    wire        fl_cyc, fl_stb, fl_ack;
    wire [13:0] fl_adr;
    wire [2:0]  fl_cti;
    wire [7:0]  fl_dat;

    cpu6502_wb u_cpu (.clk(clk), .rst(rst), .irq(uart_irq), .nmi(1'b0),
                      .wb_cyc_o(cpu_cyc), .wb_stb_o(cpu_stb), .wb_we_o(cpu_we), .wb_adr_o(cpu_adr),
                      .wb_dat_o(cpu_dat), .wb_dat_i(dat_s2m), .wb_ack_i(cpu_ack),
                      .sync(sync), .lock(lock));

    wb_arbiter u_arb (.clk(clk), .rst(rst),
                      .m0_cyc(dma_cyc), .m0_stb(dma_stb), .m0_we(dma_we), .m0_adr(dma_adr),
                      .m0_dat(8'h00), .m0_ack(dma_ack),
                      .m1_cyc(cpu_cyc), .m1_stb(cpu_stb), .m1_we(cpu_we), .m1_adr(cpu_adr),
                      .m1_dat(cpu_dat), .m1_ack(cpu_ack),
                      .s_cyc(cyc), .s_stb(stb), .s_we(we), .s_adr(adr), .s_dat(dat_m2s),
                      .s_ack(ack), .gnt0(gnt_dma), .gnt1(gnt_cpu));

    wb_intercon u_bus (.clk(clk), .m_cyc(cyc), .m_stb(stb), .m_adr(adr),
                       .m_dat_o(dat_s2m), .m_ack(ack),
                       .ram_stb(ram_stb), .flash_stb(flash_stb), .uart_stb(uart_stb),
                       .video_stb(video_stb), .cache_stb(cache_stb),
                       .ram_dat(ram_dat), .ram_ack(ram_ack), .flash_dat(flash_dat),
                       .flash_ack(flash_ack), .uart_dat(uart_dat), .uart_ack(uart_ack),
                       .video_dat(video_dat), .video_ack(video_ack),
                       .cache_dat(cache_dat), .cache_ack(cache_ack));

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

    wire unused = &{1'b0, sync, lock, gnt_dma, gnt_cpu};
endmodule

`default_nettype none
`timescale 1ns/1ps

// The SoC: a 6502 and four slaves on a Wishbone B4 bus.
//
//              +-----------+
//   irq <------|   UART    |<--- rx      (pins)
//    |         |  $D200    |---> tx
//    v         +-----------+
//  +------+         |
//  | 6502 |   +-----+------------+-------------+--------------+
//  |  WB  |===|  interconnect: address decoder, data/ACK mux    |
//  |master|   +-----+------------+-------------+--------------+
//  +------+         |            |             |
//              +---------+  +----------+  +-----------+
//              |  RAM    |  |  FRAME-  |  | SPI FLASH |---> spi_cs_n, sck, mosi
//              | $0000-  |  |  BUFFER  |  | controller|<--- spi_miso  (pins)
//              |  $9FFF  |  |  $A000-  |  |  $C000-   |
//              +---------+  +----------+  +-----------+
//
// Pins: the UART and the SPI flash bus; the framebuffer's video port is
// brought out for a display (the testbench reads the picture through it).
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
    // video read port
    input  wire [12:0] vid_adr,
    output wire [7:0]  vid_dat
);
    // master side
    wire        cyc, stb, we, ack, sync;
    wire [15:0] adr;
    wire [7:0]  dat_m2s, dat_s2m;
    wire        uart_irq;

    // slave side
    wire       ram_stb, fb_stb, flash_stb, uart_stb;
    wire [7:0] ram_dat, fb_dat, flash_dat, uart_dat;
    wire       ram_ack, fb_ack, flash_ack, uart_ack;

    cpu6502_wb u_cpu (.clk(clk), .rst(rst), .irq(uart_irq), .nmi(1'b0),
                      .wb_cyc_o(cyc), .wb_stb_o(stb), .wb_we_o(we), .wb_adr_o(adr),
                      .wb_dat_o(dat_m2s), .wb_dat_i(dat_s2m), .wb_ack_i(ack), .sync(sync));

    wb_intercon u_bus (.clk(clk), .m_cyc(cyc), .m_stb(stb), .m_adr(adr),
                       .m_dat_o(dat_s2m), .m_ack(ack),
                       .ram_stb(ram_stb), .fb_stb(fb_stb), .flash_stb(flash_stb), .uart_stb(uart_stb),
                       .ram_dat(ram_dat), .ram_ack(ram_ack), .fb_dat(fb_dat), .fb_ack(fb_ack),
                       .flash_dat(flash_dat), .flash_ack(flash_ack),
                       .uart_dat(uart_dat), .uart_ack(uart_ack));

    wb_ram u_ram (.clk(clk), .wb_stb_i(ram_stb), .wb_we_i(we), .wb_adr_i(adr),
                  .wb_dat_i(dat_m2s), .wb_dat_o(ram_dat), .wb_ack_o(ram_ack));

    wb_framebuffer u_fb (.clk(clk), .wb_stb_i(fb_stb), .wb_we_i(we), .wb_adr_i(adr[12:0]),   // $A000 is 8 KB aligned
                         .wb_dat_i(dat_m2s), .wb_dat_o(fb_dat), .wb_ack_o(fb_ack),
                         .vid_adr(vid_adr), .vid_dat(vid_dat));

    wb_spiflash u_flash (.clk(clk), .rst(rst), .wb_stb_i(flash_stb), .wb_we_i(we),
                         .wb_adr_i(adr[13:0]), .wb_dat_o(flash_dat), .wb_ack_o(flash_ack),
                         .spi_cs_n(spi_cs_n), .spi_sck(spi_sck), .spi_mosi(spi_mosi),
                         .spi_miso(spi_miso));

    wb_uart16550 u_uart (.clk(clk), .rst(rst), .wb_stb_i(uart_stb), .wb_we_i(we),
                         .wb_adr_i(adr[2:0]), .wb_dat_i(dat_m2s), .wb_dat_o(uart_dat),
                         .wb_ack_o(uart_ack), .tx(uart_tx), .rx(uart_rx), .irq(uart_irq));

    wire unused = &{1'b0, sync, adr[15:13]};
endmodule

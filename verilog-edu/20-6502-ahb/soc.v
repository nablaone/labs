`default_nettype none
`timescale 1ns/1ps

// The SoC on ARM's AMBA buses: AHB-Lite for memory, APB for peripherals -
// the layout of a Cortex-M microcontroller, with a 6502 as the master.
//
//                       AHB-Lite (system bus)
//  +------+  HADDR, HTRANS,      +---------+      +-------+
//  | 6502 |  HWRITE, HWDATA ---->| decoder |--+-->|  RAM  |  $0000-$BFFF
//  |      |<------ HRDATA, ------|  + mux  |  |   +-------+
//  +------+        HREADY        +---------+  |   +-------+   private    +-------+
//                                             +-->| CACHE |--AHB-Lite--->| FLASH |---> SPI pins
//                                             |   +-------+  (bursts)    +-------+
//                                             |       ^ registers
//                                             |   +---------+    APB     |
//                                             +-->| AHB-APB |------------+
//                                                 | bridge  |----------------->+------+
//                                                 +---------+                  | UART |---> tx, rx
//                                                     $D000-$D7FF              +------+  irq -> 6502
//
// One master, so no arbiter. Two buses, each fit for its job: AHB pipelined
// and with bursts for the memories, APB simple and slow for registers.
// System clock: 25.175 MHz (the clock of lessons 15-19).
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
    input  wire        spi_miso
);
    // ---- AHB-Lite system bus ----
    wire [15:0] haddr;
    wire [1:0]  htrans;
    wire [2:0]  hsize, hburst;
    wire        hwrite, hmastlock, hready;
    wire [7:0]  hwdata, hrdata;
    wire        sync, rdy, uart_irq;

    wire        hsel_ram, hsel_flash, hsel_apb;
    wire [7:0]  hrdata_ram, hrdata_flash, hrdata_apb;
    wire        hreadyout_ram, hreadyout_flash, hreadyout_apb;

    // ---- private AHB-Lite: cache -> flash controller ----
    wire [13:0] f_haddr;
    wire [1:0]  f_htrans;
    wire [2:0]  f_hburst;
    wire [7:0]  f_hrdata;
    wire        f_hready;

    // ---- APB ----
    wire [11:0] paddr;
    wire        pwrite, penable, psel_uart, psel_cache;
    wire [7:0]  pwdata, prdata_uart, prdata_cache;
    wire        pready_uart, pready_cache;

    cpu6502_ahb u_cpu (.clk(clk), .rst(rst), .irq(uart_irq), .nmi(1'b0),
                       .haddr(haddr), .htrans(htrans), .hwrite(hwrite), .hsize(hsize),
                       .hburst(hburst), .hmastlock(hmastlock), .hwdata(hwdata),
                       .hrdata(hrdata), .hready(hready), .sync(sync), .rdy(rdy));

    ahb_decoder u_dec (.clk(clk), .rst(rst), .haddr(haddr),
                       .hsel_ram(hsel_ram), .hsel_flash(hsel_flash), .hsel_apb(hsel_apb),
                       .hrdata_ram(hrdata_ram),     .hreadyout_ram(hreadyout_ram),
                       .hrdata_flash(hrdata_flash), .hreadyout_flash(hreadyout_flash),
                       .hrdata_apb(hrdata_apb),     .hreadyout_apb(hreadyout_apb),
                       .hrdata(hrdata), .hready_o(hready));

    ahb_ram u_ram (.clk(clk), .rst(rst), .hsel(hsel_ram), .haddr(haddr), .htrans(htrans),
                   .hwrite(hwrite), .hwdata(hwdata), .hready(hready),
                   .hrdata(hrdata_ram), .hreadyout(hreadyout_ram));

    ahb_cache u_cache (.clk(clk), .rst(rst),
                       .hsel(hsel_flash), .haddr(haddr[13:0]), .htrans(htrans), .hwrite(hwrite),
                       .hready(hready), .hrdata(hrdata_flash), .hreadyout(hreadyout_flash),
                       .m_haddr(f_haddr), .m_htrans(f_htrans), .m_hburst(f_hburst),
                       .m_hrdata(f_hrdata), .m_hready(f_hready),
                       .psel(psel_cache), .penable(penable), .pwrite(pwrite), .paddr(paddr[2:0]),
                       .pwdata(pwdata), .prdata(prdata_cache), .pready(pready_cache));

    ahb_spiflash u_flash (.clk(clk), .rst(rst), .haddr(f_haddr), .htrans(f_htrans),
                          .hrdata(f_hrdata), .hreadyout(f_hready),
                          .spi_cs_n(spi_cs_n), .spi_sck(spi_sck), .spi_mosi(spi_mosi),
                          .spi_miso(spi_miso));

    ahb2apb u_apb (.clk(clk), .rst(rst),
                   .hsel(hsel_apb), .haddr(haddr[11:0]), .htrans(htrans), .hwrite(hwrite),
                   .hwdata(hwdata), .hready(hready), .hrdata(hrdata_apb), .hreadyout(hreadyout_apb),
                   .paddr(paddr), .pwrite(pwrite), .pwdata(pwdata), .penable(penable),
                   .psel_uart(psel_uart), .psel_cache(psel_cache),
                   .prdata_uart(prdata_uart),   .pready_uart(pready_uart),
                   .prdata_cache(prdata_cache), .pready_cache(pready_cache));

    apb_uart16550 u_uart (.clk(clk), .rst(rst), .psel(psel_uart), .penable(penable),
                          .pwrite(pwrite), .paddr(paddr[2:0]), .pwdata(pwdata),
                          .prdata(prdata_uart), .pready(pready_uart),
                          .tx(uart_tx), .rx(uart_rx), .irq(uart_irq));

    wire unused = &{1'b0, hsize, hburst, hmastlock, f_hburst, sync, rdy, haddr[15:14], paddr[11:3]};
endmodule

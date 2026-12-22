`default_nettype none
`timescale 1ns/1ps

// Two 6502 cores (17) and the GPU (21) on one Wishbone bus.
//
//  +--------------+
//  | core 0       |                                 +--> RAM   $0000-$7FFF
//  | 6502 + 512 B |--+   +---------+    +--------+  +--> ROM   $C000-$FFFF
//  +--------------+  +-->|         |    | inter- |--+--> UART  $D200  (irq -> core 0)
//  +--------------+      | arbiter |--->| con    |  +--> GPU   $D400 --> [its own VRAM] --> display
//  | core 1       |--+-->|         |    +--------+  +--> SYSCTL $D600 (core 1 run)
//  | 6502 + 512 B |      +---------+
//  +--------------+
//
// 17's third master, the video DMA, is gone: the GPU shows the picture from
// its own memory, so the display takes nothing from the CPUs' bus.
module soc_gpu (
    input  wire clk,
    input  wire rst,
    input  wire vid_rst,
    output wire uart_tx,
    input  wire uart_rx,
    output wire vid_hsync,
    output wire vid_vsync,
    output wire vid_de,
    output wire vid_pixel,
    // for LEDs
    output wire uart_wr,
    output wire core1_run
);
    // ---- masters ----
    wire        c0_cyc, c0_stb, c0_we, c0_ack, c0_sync, c0_lock, c0_local;
    wire        c1_cyc, c1_stb, c1_we, c1_ack, c1_sync, c1_lock, c1_local;
    wire [15:0] c0_adr, c1_adr;
    wire [7:0]  c0_dat, c1_dat;
    wire        uart_irq;

    // ---- the shared bus (after the arbiter) ----
    wire        cyc, stb, we, ack, no_ack;
    wire [2:0]  gnt;
    wire [15:0] adr;
    wire [7:0]  dat_m2s, dat_s2m;

    // ---- slaves ----
    wire       ram_stb, rom_stb, uart_stb, gpu_stb, sys_stb;
    wire [7:0] ram_dat, rom_dat, uart_dat, gpu_dat, sys_dat;
    wire       ram_ack, rom_ack, uart_ack, gpu_ack, sys_ack;

    cpu6502_wb #(.CORE_ID(8'd0)) u_core0 (.clk(clk), .rst(rst), .irq(uart_irq), .nmi(1'b0),
        .wb_cyc_o(c0_cyc), .wb_stb_o(c0_stb), .wb_we_o(c0_we), .wb_adr_o(c0_adr),
        .wb_dat_o(c0_dat), .wb_dat_i(dat_s2m), .wb_ack_i(c0_ack),
        .sync(c0_sync), .lock(c0_lock), .local_ack(c0_local));

    cpu6502_wb #(.CORE_ID(8'd1)) u_core1 (.clk(clk), .rst(rst || !core1_run), .irq(1'b0), .nmi(1'b0),
        .wb_cyc_o(c1_cyc), .wb_stb_o(c1_stb), .wb_we_o(c1_we), .wb_adr_o(c1_adr),
        .wb_dat_o(c1_dat), .wb_dat_i(dat_s2m), .wb_ack_i(c1_ack),
        .sync(c1_sync), .lock(c1_lock), .local_ack(c1_local));

    wb_arbiter u_arb (.clk(clk), .rst(rst),
        .m0_cyc(1'b0), .m0_stb(1'b0), .m0_we(1'b0), .m0_adr(16'd0), .m0_dat(8'd0), .m0_ack(no_ack),
        .m1_cyc(c0_cyc), .m1_stb(c0_stb), .m1_we(c0_we), .m1_adr(c0_adr), .m1_dat(c0_dat), .m1_ack(c0_ack),
        .m2_cyc(c1_cyc), .m2_stb(c1_stb), .m2_we(c1_we), .m2_adr(c1_adr), .m2_dat(c1_dat), .m2_ack(c1_ack),
        .s_cyc(cyc), .s_stb(stb), .s_we(we), .s_adr(adr), .s_dat(dat_m2s), .s_ack(ack), .gnt(gnt));

    wb_intercon u_bus (.clk(clk), .m_cyc(cyc), .m_stb(stb), .m_adr(adr),
        .m_dat_o(dat_s2m), .m_ack(ack),
        .ram_stb(ram_stb), .rom_stb(rom_stb), .uart_stb(uart_stb), .gpu_stb(gpu_stb), .sys_stb(sys_stb),
        .ram_dat(ram_dat), .ram_ack(ram_ack), .rom_dat(rom_dat), .rom_ack(rom_ack),
        .uart_dat(uart_dat), .uart_ack(uart_ack), .gpu_dat(gpu_dat), .gpu_ack(gpu_ack),
        .sys_dat(sys_dat), .sys_ack(sys_ack));

    wb_ram #(.SIZE(32768)) u_ram (.clk(clk), .wb_stb_i(ram_stb), .wb_we_i(we), .wb_adr_i(adr),
        .wb_dat_i(dat_m2s), .wb_dat_o(ram_dat), .wb_ack_o(ram_ack));

    wb_rom u_rom (.clk(clk), .wb_stb_i(rom_stb), .wb_we_i(we), .wb_adr_i(adr[13:0]),
        .wb_dat_o(rom_dat), .wb_ack_o(rom_ack));

    wb_uart16550 u_uart (.clk(clk), .rst(rst), .wb_stb_i(uart_stb), .wb_we_i(we),
        .wb_adr_i(adr[2:0]), .wb_dat_i(dat_m2s), .wb_dat_o(uart_dat),
        .wb_ack_o(uart_ack), .tx(uart_tx), .rx(uart_rx), .irq(uart_irq));

    wb_gpu u_gpu (.clk(clk), .rst(rst), .vid_rst(vid_rst), .wb_stb_i(gpu_stb), .wb_we_i(we),
        .wb_adr_i(adr[3:0]), .wb_dat_i(dat_m2s), .wb_dat_o(gpu_dat), .wb_ack_o(gpu_ack),
        .vid_hsync(vid_hsync), .vid_vsync(vid_vsync), .vid_de(vid_de), .vid_pixel(vid_pixel));

    wb_sysctl u_sys (.clk(clk), .rst(rst), .wb_stb_i(sys_stb), .wb_we_i(we), .wb_adr_i(adr[2:0]),
        .wb_dat_i(dat_m2s), .wb_dat_o(sys_dat), .wb_ack_o(sys_ack), .core1_run(core1_run));

    assign uart_wr = uart_stb & we;

    wire unused = &{1'b0, c0_sync, c0_lock, c0_local, c1_sync, c1_lock, c1_local, gnt, no_ack};
endmodule

`default_nettype none
`timescale 1ns/1ps

// One core: the 6502, its private memory, its coherent L1 cache, and a
// Wishbone master port.
//
//   +---------------------------------- core ------------------------------+
//   |                                                                       |
//   |  6502 --addr--+--> $0000-$01FF  private RAM (zero page, stack)        |
//   |               +--> reads of RAM and flash: L1 --hit--> answered here  |
//   |               |                      |  ^                             |
//   |               |                      |  +-- snoop: other masters'     |
//   |               |                      |      writes on the bus         |
//   |               |                      +--miss: 8-byte line fill--+     |
//   |               +--> writes (through), I/O, locked reads ---------+-----+--> shared bus
//   +-----------------------------------------------------------------------+
//
// What goes where:
//   - RAM ($0200-$9FFF) and flash reads: through the L1. RAM is shared - kept
//     coherent by write-through and snooping (see l1cache.v). DCACHE = 0
//     caches flash only, as in lesson 18.
//   - the screen ($A000-$BFFF): never cached - the CPU writes it, the video
//     DMA reads it; a cached copy would only take room from the code.
//   - writes: always to the bus (write-through); the L1 updates its copy too.
//   - locked reads (the read of INC/DEC/shifts on memory, e.g. LSR lock): to
//     the bus, never from the cache. The bus is held from this read to the
//     last write, so the value read is memory's, and nobody can change it in
//     between - the instruction stays atomic.
//   - I/O ($D000-$D7FF): never cached - a device register is not memory.
//
// Private memory: the 6502's zero page and stack are at fixed addresses; each
// core gets its own 512 bytes (see lesson 17).
//
// Who am I: the CPU gets CORE_ID on its core_id input, and the CID instruction
// (opcode $02) loads it into A.
//
// The bus: CYC per access, dropped for one clock after each ACK so the arbiter
// can switch; held through read-modify-write (lock) and through a whole L1
// line fill (a block cycle).
//
// L1 = 0 builds the core without its cache (as in lesson 17), for comparison.
module cpu6502_wb #(
    parameter [7:0] CORE_ID = 8'd0,
    parameter       L1      = 1,
    parameter       DCACHE  = 1        // 1: the L1 caches shared RAM too (coherent)
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        irq,
    input  wire        nmi,
    // Wishbone master
    output wire        wb_cyc_o,
    output wire        wb_stb_o,
    output wire        wb_we_o,
    output wire [15:0] wb_adr_o,
    output wire [7:0]  wb_dat_o,
    input  wire [7:0]  wb_dat_i,
    input  wire        wb_ack_i,
    // snoop: the shared bus, as everyone sees it
    input  wire        bus_wr_done,    // a write completes on the shared bus this clock
    input  wire [15:0] bus_adr,
    // for the testbench
    output wire        sync,
    output wire        lock,
    output wire        local_ack,
    output wire        l1_ack
);
    wire [15:0] addr;
    wire [7:0]  data_out, data_in;
    wire        we, rdy;

    cpu6502 u_cpu (.clk(clk), .rst(rst), .irq(irq), .nmi(nmi), .rdy(rdy), .core_id(CORE_ID),
                   .addr(addr), .data_in(data_in), .data_out(data_out),
                   .we(we), .sync(sync), .lock(lock));

    // ---- where does this access go? ----
    wire is_local = (addr < 16'h0200);
    wire is_flash = (addr >= 16'hC000) && !(addr >= 16'hD000 && addr < 16'hD800);
    // cacheable RAM: not the screen ($A000-$BFFF) - the video DMA reads it and
    // the CPU mostly writes it, so caching it only evicts code (see the README)
    wire is_ram   = (addr >= 16'h0200) && (addr < 16'hA000);
    wire is_l1    = (L1 != 0) && (is_flash || (DCACHE != 0 && is_ram)) && !we && !lock;
    wire is_bus   = !is_local && !is_l1;

    // ---- private RAM ----
    reg [7:0] ram [0:511];
    reg [7:0] local_dat;
    reg       lack;
    always @(posedge clk) begin
        lack <= !rst && is_local && !lack;
        if (!rst && is_local && !lack) begin
            if (we) ram[addr[8:0]] <= data_out;
            local_dat <= ram[addr[8:0]];
        end
    end
    assign local_ack = lack;

    // ---- L1 cache ----
    wire [7:0]  l1_dat;
    wire        l1_fill, l1_last;
    wire        direct_ack = wb_ack_i && !l1_fill;
    wire [15:0] l1_adr;
    // snoop: a write completes on the bus, and it is not ours (ours would ACK us)
    wire snoop = bus_wr_done && !wb_ack_i;

    l1cache u_l1 (.clk(clk), .rst(rst), .req(!rst && is_l1), .adr(addr),
                  .dat(l1_dat), .ack(l1_ack),
                  .wr(direct_ack && we && (DCACHE != 0) && is_ram), .wr_dat(data_out),
                  .inv((L1 != 0) && (DCACHE != 0) && snoop), .inv_adr(bus_adr),
                  .m_cyc(l1_fill), .m_adr(l1_adr), .m_dat(wb_dat_i), .m_ack(wb_ack_i && l1_fill),
                  .m_last(l1_last));

    // ---- the bus: a line fill, or the CPU's own access ----
    reg gap;                                   // the clock after a bus access: bus released
    always @(posedge clk)
        gap <= !rst && ((direct_ack && !lock) || (l1_fill && wb_ack_i && l1_last));

    assign wb_cyc_o = l1_fill || (!rst && !gap && is_bus);
    assign wb_stb_o = wb_cyc_o;
    assign wb_we_o  = l1_fill ? 1'b0   : we;
    assign wb_adr_o = l1_fill ? l1_adr : addr;
    assign wb_dat_o = data_out;

    assign rdy     = is_local ? lack      : is_l1 ? l1_ack : direct_ack;
    assign data_in = is_local ? local_dat : is_l1 ? l1_dat : wb_dat_i;
endmodule

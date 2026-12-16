`default_nettype none
`timescale 1ns/1ps

// One core: the 6502, its private memory, its L1 cache, and a Wishbone
// master port.
//
//   +---------------------------------- core ------------------------------+
//   |                                                                       |
//   |  6502 --addr--+--> $0000-$01FF  private RAM (zero page, stack)        |
//   |               +--> flash reads  L1 cache --hit--> answered here       |
//   |               |                    |                                  |
//   |               |                    +--miss: 8-byte line fill--+       |
//   |               +--> everything else (RAM, I/O, writes) ---------+-------+--> shared bus
//   +-----------------------------------------------------------------------+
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
    parameter       L1      = 1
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
    wire is_l1    = (L1 != 0) && is_flash && !we;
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
    wire [15:0] l1_adr;
    l1cache u_l1 (.clk(clk), .rst(rst), .req(!rst && is_l1), .adr(addr),
                  .dat(l1_dat), .ack(l1_ack),
                  .m_cyc(l1_fill), .m_adr(l1_adr), .m_dat(wb_dat_i), .m_ack(wb_ack_i && l1_fill),
                  .m_last(l1_last));

    // ---- the bus: a line fill, or the CPU's own access ----
    reg gap;                                   // the clock after a bus access: bus released
    wire direct_ack = wb_ack_i && !l1_fill;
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

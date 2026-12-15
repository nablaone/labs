`default_nettype none
`timescale 1ns/1ps

// The 6502 as a Wishbone B4 (classic) master that shares the bus.
//
// CYC is the master's claim on the bus. The arbiter may give the bus to
// another master only while the owner holds CYC low. So after every access the
// CPU drops CYC for one clock - the gap in which the arbiter can switch:
//
//   clock      1       2       3       4       5       6
//   CYC,STB  ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\_______/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\_______
//   ACK      ________/‾‾‾‾‾‾‾\_______________/‾‾‾‾‾‾‾\_______
//   ADR      ===< A1           >......< A2           >.......
//                  ask  answer   gap   ask  answer   gap
//
// Three clocks per 6502 cycle (lesson 14: two). The price of being polite.
//
// Except inside a read-modify-write instruction (INC, DEC, ASL, LSR, ROL, ROR
// on memory): there the CPU's lock output is high and CYC stays high from the
// read to the last write - Wishbone's RMW cycle. No other master can change
// the byte between the read and the write, so the instruction is atomic.
module cpu6502_wb (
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
    output wire        lock
);
    reg gap;                                   // the clock after an access: bus released
    always @(posedge clk)
        gap <= !rst && wb_ack_i && !lock;

    assign wb_cyc_o = !rst && !gap;
    assign wb_stb_o = wb_cyc_o;

    // During the gap ACK is low, so RDY holds the CPU on its next access.
    cpu6502 u_cpu (.clk(clk), .rst(rst), .irq(irq), .nmi(nmi), .rdy(wb_ack_i),
                   .addr(wb_adr_o), .data_in(wb_dat_i), .data_out(wb_dat_o),
                   .we(wb_we_o), .sync(sync), .lock(lock));
endmodule

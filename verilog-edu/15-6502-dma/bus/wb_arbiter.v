`default_nettype none
`timescale 1ns/1ps

// Wishbone arbiter: two masters, one bus. Picks who drives the shared bus and
// routes the answer (ACK) back to that master only.
//
// The rule is Wishbone's: the owner keeps the bus for as long as it holds CYC.
// When it drops CYC, the arbiter grants the bus to a requester - by fixed
// priority, video first: the screen has a deadline (the next line must be in
// the line buffer before the beam gets there), the CPU only gets slower.
//
//   m0 = video DMA (high priority)
//   m1 = CPU
//
// The grant is decided combinationally from the CYC lines, so a free bus is
// handed over in the same clock - no lost clock per switch. The owner is
// remembered in a register so that a lower-priority owner is not thrown off
// in the middle of its cycle when the video asks.
module wb_arbiter (
    input  wire        clk,
    input  wire        rst,
    // master 0: video DMA
    input  wire        m0_cyc, input wire m0_stb, input wire m0_we,
    input  wire [15:0] m0_adr, input wire [7:0] m0_dat,
    output wire        m0_ack,
    // master 1: CPU
    input  wire        m1_cyc, input wire m1_stb, input wire m1_we,
    input  wire [15:0] m1_adr, input wire [7:0] m1_dat,
    output wire        m1_ack,
    // the shared bus, to the interconnect
    output wire        s_cyc, output wire s_stb, output wire s_we,
    output wire [15:0] s_adr, output wire [7:0] s_dat,
    input  wire        s_ack,
    // who has the bus (for the testbench)
    output wire        gnt0,
    output wire        gnt1
);
    reg owner;                                 // last granted master: 0 or 1

    // keep the owner while it holds CYC; otherwise priority: m0, then m1
    wire keep = owner ? m1_cyc : m0_cyc;
    wire pick = keep ? owner : (m0_cyc ? 1'b0 : 1'b1);

    always @(posedge clk)
        owner <= rst ? 1'b1 : pick;

    assign gnt0 = (pick == 1'b0) && m0_cyc;
    assign gnt1 = (pick == 1'b1) && m1_cyc;

    assign s_cyc = pick ? m1_cyc : m0_cyc;
    assign s_stb = pick ? m1_stb : m0_stb;
    assign s_we  = pick ? m1_we  : m0_we;
    assign s_adr = pick ? m1_adr : m0_adr;
    assign s_dat = pick ? m1_dat : m0_dat;

    assign m0_ack = gnt0 && s_ack;
    assign m1_ack = gnt1 && s_ack;
endmodule

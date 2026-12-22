`default_nettype none
`timescale 1ns/1ps

// Wishbone arbiter: three masters, one bus.
//
//   m0 = video DMA   fixed priority: it has a deadline
//   m1 = core 0  \   round-robin between them: when both want the bus,
//   m2 = core 1  /   the one that did not have it last time goes first
//
// As in lesson 15, the owner keeps the bus for as long as it holds CYC, and the
// decision is made in the same clock the bus becomes free.
//
// Why round-robin: with fixed priority core 0 > core 1, whenever both were
// waiting core 0 would win, every time. Here the CPUs drop CYC for a clock after
// each access, which already lets the other one in - but a locked RMW loop, or
// a third CPU, would starve the loser. Round-robin guarantees each its turn.
module wb_arbiter (
    input  wire        clk,
    input  wire        rst,
    // master 0: video DMA
    input  wire        m0_cyc, input wire m0_stb, input wire m0_we,
    input  wire [15:0] m0_adr, input wire [7:0] m0_dat,
    output wire        m0_ack,
    // master 1: core 0
    input  wire        m1_cyc, input wire m1_stb, input wire m1_we,
    input  wire [15:0] m1_adr, input wire [7:0] m1_dat,
    output wire        m1_ack,
    // master 2: core 1
    input  wire        m2_cyc, input wire m2_stb, input wire m2_we,
    input  wire [15:0] m2_adr, input wire [7:0] m2_dat,
    output wire        m2_ack,
    // the shared bus, to the interconnect
    output reg         s_cyc, output reg s_stb, output reg s_we,
    output reg  [15:0] s_adr, output reg [7:0] s_dat,
    input  wire        s_ack,
    // who has the bus (one-hot), for the testbench
    output wire [2:0]  gnt
);
    reg [1:0] owner;                           // last granted master
    reg       last_cpu;                        // 0: core 0 had the bus last, 1: core 1

    wire [2:0] cyc  = {m2_cyc, m1_cyc, m0_cyc};
    wire       keep = cyc[owner];

    reg [1:0] pick;
    always @(*)
        if (keep)                 pick = owner;
        else if (m0_cyc)          pick = 2'd0;
        else if (m1_cyc && m2_cyc) pick = last_cpu ? 2'd1 : 2'd2;   // the other one's turn
        else if (m2_cyc)          pick = 2'd2;
        else                      pick = 2'd1;

    always @(posedge clk)
        if (rst) begin owner <= 2'd1; last_cpu <= 1'b1; end
        else begin
            owner <= pick;
            if (pick == 2'd1 && m1_cyc) last_cpu <= 1'b0;
            if (pick == 2'd2 && m2_cyc) last_cpu <= 1'b1;
        end

    assign gnt = cyc & (3'b001 << pick);

    always @(*)
        case (pick)
            2'd0:    begin s_cyc = m0_cyc; s_stb = m0_stb; s_we = m0_we; s_adr = m0_adr; s_dat = m0_dat; end
            2'd2:    begin s_cyc = m2_cyc; s_stb = m2_stb; s_we = m2_we; s_adr = m2_adr; s_dat = m2_dat; end
            default: begin s_cyc = m1_cyc; s_stb = m1_stb; s_we = m1_we; s_adr = m1_adr; s_dat = m1_dat; end
        endcase

    assign m0_ack = gnt[0] && s_ack;
    assign m1_ack = gnt[1] && s_ack;
    assign m2_ack = gnt[2] && s_ack;
endmodule

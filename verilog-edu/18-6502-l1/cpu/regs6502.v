`default_nettype none
`timescale 1ns/1ps

// The 6502's registers:
//
//   A   accumulator   - the only register the ALU computes into (ADC, AND, ...)
//   X   index         - counters, table offsets (LDA $1000,X)
//   Y   index         - same, with a few different addressing modes
//   SP  stack pointer - the stack is the page $0100-$01FF; SP is the low byte.
//                       Push: write to $0100+SP, then SP-1. Pull: SP+1, then read.
//   P   status        - the flags  N V - B D I Z C
//
// Every register loads from one input, din, when its load signal is high on the
// clock edge. The control unit (here: the testbench) decides what din carries -
// an immediate value, the ALU result, another register (TAX: din = A, load_x).
//
// P is written flag by flag: p_mask says which flags this instruction changes,
// p_in carries their new values. One mechanism covers everything:
//   ADC  -> mask N V Z C from the ALU      LDA  -> mask N Z
//   INX  -> mask N Z (C and V untouched)   SEC  -> mask C, value 1
//
// P has 6 real flip-flops. Bit 5 always reads 1; B (bit 4) is not stored at all:
// it only exists in the copy of P pushed to the stack (1 for PHP/BRK, 0 for IRQ).
// Here p shows B=1, as PHP would push it.
//
// Reset, like the real chip: I=1 (interrupts off), SP=$FD (the reset sequence
// does three fake pushes, $00 -> $FD). A, X, Y and the other flags are undefined;
// the program's start-up code must set them (SEI, CLD, LDX #$FF, TXS).
module regs6502 (
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] din,          // value to load
    input  wire       load_a,
    input  wire       load_x,
    input  wire       load_y,
    input  wire       load_sp,
    input  wire       sp_inc,       // pull: SP+1
    input  wire       sp_dec,       // push: SP-1
    input  wire [7:0] p_mask,       // which flags to write, bit layout as P: N V - B D I Z C
    input  wire [7:0] p_in,         // their new values
    output reg  [7:0] a,
    output reg  [7:0] x,
    output reg  [7:0] y,
    output reg  [7:0] sp,
    output wire [7:0] p
);
    reg n, v, d, i, z, c;

    always @(posedge clk) begin
        if (load_a) a <= din;
        if (load_x) x <= din;
        if (load_y) y <= din;
    end

    always @(posedge clk)
        if (rst)          sp <= 8'hFD;
        else if (load_sp) sp <= din;
        else if (sp_inc)  sp <= sp + 8'd1;
        else if (sp_dec)  sp <= sp - 8'd1;

    always @(posedge clk)
        if (rst) i <= 1'b1;
        else begin
            if (p_mask[7]) n <= p_in[7];
            if (p_mask[6]) v <= p_in[6];
            if (p_mask[3]) d <= p_in[3];
            if (p_mask[2]) i <= p_in[2];
            if (p_mask[1]) z <= p_in[1];
            if (p_mask[0]) c <= p_in[0];
        end

    assign p = {n, v, 1'b1, 1'b1, d, i, z, c};

    // Bits 5 and 4 of p_mask/p_in have no flip-flop behind them.
    wire unused = &{1'b0, p_mask[5:4], p_in[5:4]};
endmodule

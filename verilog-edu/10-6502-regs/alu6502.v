`default_nettype none
`timescale 1ns/1ps

// The 6502's ALU: 8 bits, with the status flags the CPU keeps in register P.
//
//   N  negative  - bit 7 of the result (the sign bit, if you read it as signed)
//   V  overflow  - the SIGNED result does not fit in -128..127 (ADC, SBC only)
//   Z  zero      - the result is 0
//   C  carry     - unsigned carry out of bit 7 (ADC, CMP, shifts);
//                  for SBC/CMP it means "no borrow": C=1 when a >= b
//
// Flags an instruction does not change pass straight through (c_in -> c_out,
// v_in -> v_out), so the CPU can always write all four back into P.
//
// One adder does ADC, SBC and CMP, as in the real chip:
//   a - b  =  a + ~b + 1        (two's complement)
//   SBC  = a + ~b + C           (C=1: no borrow pending, C=0: subtract 1 more)
//   CMP  = a + ~b + 1           (a SBC that ignores C and keeps only the flags)
//
// Not included: decimal mode (D flag, BCD arithmetic) - see the README exercises.
module alu6502 (
    input  wire [3:0] op,
    input  wire [7:0] a,        // accumulator (or X/Y for CMP; the value shifted)
    input  wire [7:0] b,        // operand from memory
    input  wire       c_in,     // C flag before the instruction
    input  wire       v_in,     // V flag before the instruction
    output reg  [7:0] result,   // named "result", not "y": Y is a 6502 register
    output wire       n_out,
    output reg        v_out,
    output wire       z_out,
    output reg        c_out
);
    localparam OP_ADC = 4'd0, OP_SBC = 4'd1, OP_CMP = 4'd2,
               OP_AND = 4'd3, OP_ORA = 4'd4, OP_EOR = 4'd5,
               OP_ASL = 4'd6, OP_LSR = 4'd7, OP_ROL = 4'd8, OP_ROR = 4'd9;

    // The shared adder. For subtraction b is inverted on its way in.
    wire       subtract  = (op == OP_SBC) || (op == OP_CMP);
    wire [7:0] b_add     = subtract ? ~b : b;
    wire       carry_add = (op == OP_CMP) ? 1'b1 : c_in;
    wire [8:0] sum       = {1'b0, a} + {1'b0, b_add} + {8'd0, carry_add};

    // Signed overflow: both inputs have the same sign, the result has the other.
    // (Two positives cannot add up to a negative, two negatives to a positive.)
    wire overflow = (a[7] == b_add[7]) && (sum[7] != a[7]);

    always @(*) begin
        // Defaults first: every output is assigned on every path (no latches),
        // and "flag unchanged" is simply the default.
        result = a;
        c_out  = c_in;
        v_out  = v_in;
        case (op)
            OP_ADC, OP_SBC: begin result = sum[7:0]; c_out = sum[8]; v_out = overflow; end
            OP_CMP:         begin result = sum[7:0]; c_out = sum[8]; end   // V unchanged
            OP_AND:         result = a & b;
            OP_ORA:         result = a | b;
            OP_EOR:         result = a ^ b;
            OP_ASL:         begin result = {a[6:0], 1'b0}; c_out = a[7]; end
            OP_LSR:         begin result = {1'b0, a[7:1]}; c_out = a[0]; end
            OP_ROL:         begin result = {a[6:0], c_in}; c_out = a[7]; end   // 9-bit rotate through C
            OP_ROR:         begin result = {c_in, a[7:1]}; c_out = a[0]; end
            default:        ;
        endcase
    end

    assign n_out = result[7];
    assign z_out = (result == 8'd0);
endmodule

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
// Decimal mode (d = 1, the D flag; ADC and SBC only): a and b are BCD, two
// digits 0-9 per byte, and the result is BCD too: $19 + $28 = $47, not $41.
// The binary sum is corrected digit by digit: a digit over 9 gets +6 to skip
// the six codes $A-$F, and carries into the next digit. Flags as on the NMOS
// 6502: ADC takes C from the corrected sum, N and V from the high digit before
// its correction, Z from the binary sum; SBC takes all flags from the binary
// difference and only corrects the result.
module alu6502 (
    input  wire [3:0] op,
    input  wire [7:0] a,        // accumulator (or X/Y for CMP; the value shifted)
    input  wire [7:0] b,        // operand from memory
    input  wire       c_in,     // C flag before the instruction
    input  wire       v_in,     // V flag before the instruction
    input  wire       d,        // decimal mode (ADC/SBC only; the CPU passes 0 for the rest)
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

    // Decimal correction, ADC (Bruce Clark's description of the NMOS 6502).
    reg [5:0] dal;                     // low digit sum, corrected; bit 4 = carry to the high digit
    reg [9:0] das;                     // whole sum, before and after the high-digit correction
    reg       dan, dav;
    always @(*) begin
        dal = {2'b00, a[3:0]} + {2'b00, b[3:0]} + {5'd0, c_in};
        if (dal >= 6'd10) dal = ((dal + 6'd6) & 6'h0F) + 6'h10;
        das = {2'b00, a[7:4], 4'h0} + {2'b00, b[7:4], 4'h0} + {4'd0, dal};
        dan = das[7];
        dav = (a[7] == b[7]) && (das[7] != a[7]);
        if (das >= 10'h0A0) das = das + 10'h060;
    end

    // Decimal correction, SBC: digits that borrowed get -6.
    reg [5:0] dsl;
    reg [9:0] dss;
    always @(*) begin
        dsl = {2'b00, a[3:0]} - {2'b00, b[3:0]} - {5'd0, ~c_in};
        if (dsl[5]) dsl = ((dsl - 6'd6) & 6'h0F) - 6'h10;             // low digit borrowed
        dss = {2'b00, a[7:4], 4'h0} - {2'b00, b[7:4], 4'h0} + {{4{dsl[5]}}, dsl};
        if (dss[9]) dss = dss - 10'h060;                               // high digit borrowed
    end

    always @(*) begin
        // Defaults first: every output is assigned on every path (no latches),
        // and "flag unchanged" is simply the default.
        result = a;
        c_out  = c_in;
        v_out  = v_in;
        case (op)
            OP_ADC: if (d) begin result = das[7:0]; c_out = das[8]; v_out = dav; end
                    else   begin result = sum[7:0]; c_out = sum[8]; v_out = overflow; end
            OP_SBC: begin result = d ? dss[7:0] : sum[7:0]; c_out = sum[8]; v_out = overflow; end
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

    // N: decimal ADC takes it from the uncorrected high digit, decimal SBC from
    // the binary difference. Z: ADC and SBC always from the binary sum (an NMOS
    // 6502 quirk: decimal $99 + $01 = $00 leaves Z = 0).
    assign n_out = (op == OP_ADC && d) ? dan :
                   (op == OP_SBC)      ? sum[7] : result[7];
    assign z_out = (op == OP_ADC || op == OP_SBC) ? (sum[7:0] == 8'd0) : (result == 8'd0);
endmodule

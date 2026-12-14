// Generated: the documented 6502 opcodes, for the testbenches.
// Needs a 'mem' array in the including module.

// Reference clock counts: base, and how many extra clocks may be added
// (1: page crossed by an indexed read; 2: branch taken, + page crossed).
function [3:0] base_cycles(input [7:0] op);
    case (op)
        8'h00: base_cycles = 4'd7;
        8'h01: base_cycles = 4'd6;
        8'h05: base_cycles = 4'd3;
        8'h06: base_cycles = 4'd5;
        8'h08: base_cycles = 4'd3;
        8'h09: base_cycles = 4'd2;
        8'h0A: base_cycles = 4'd2;
        8'h0D: base_cycles = 4'd4;
        8'h0E: base_cycles = 4'd6;
        8'h10: base_cycles = 4'd2;
        8'h11: base_cycles = 4'd5;
        8'h15: base_cycles = 4'd4;
        8'h16: base_cycles = 4'd6;
        8'h18: base_cycles = 4'd2;
        8'h19: base_cycles = 4'd4;
        8'h1D: base_cycles = 4'd4;
        8'h1E: base_cycles = 4'd7;
        8'h20: base_cycles = 4'd6;
        8'h21: base_cycles = 4'd6;
        8'h24: base_cycles = 4'd3;
        8'h25: base_cycles = 4'd3;
        8'h26: base_cycles = 4'd5;
        8'h28: base_cycles = 4'd4;
        8'h29: base_cycles = 4'd2;
        8'h2A: base_cycles = 4'd2;
        8'h2C: base_cycles = 4'd4;
        8'h2D: base_cycles = 4'd4;
        8'h2E: base_cycles = 4'd6;
        8'h30: base_cycles = 4'd2;
        8'h31: base_cycles = 4'd5;
        8'h35: base_cycles = 4'd4;
        8'h36: base_cycles = 4'd6;
        8'h38: base_cycles = 4'd2;
        8'h39: base_cycles = 4'd4;
        8'h3D: base_cycles = 4'd4;
        8'h3E: base_cycles = 4'd7;
        8'h40: base_cycles = 4'd6;
        8'h41: base_cycles = 4'd6;
        8'h45: base_cycles = 4'd3;
        8'h46: base_cycles = 4'd5;
        8'h48: base_cycles = 4'd3;
        8'h49: base_cycles = 4'd2;
        8'h4A: base_cycles = 4'd2;
        8'h4C: base_cycles = 4'd3;
        8'h4D: base_cycles = 4'd4;
        8'h4E: base_cycles = 4'd6;
        8'h50: base_cycles = 4'd2;
        8'h51: base_cycles = 4'd5;
        8'h55: base_cycles = 4'd4;
        8'h56: base_cycles = 4'd6;
        8'h58: base_cycles = 4'd2;
        8'h59: base_cycles = 4'd4;
        8'h5D: base_cycles = 4'd4;
        8'h5E: base_cycles = 4'd7;
        8'h60: base_cycles = 4'd6;
        8'h61: base_cycles = 4'd6;
        8'h65: base_cycles = 4'd3;
        8'h66: base_cycles = 4'd5;
        8'h68: base_cycles = 4'd4;
        8'h69: base_cycles = 4'd2;
        8'h6A: base_cycles = 4'd2;
        8'h6C: base_cycles = 4'd5;
        8'h6D: base_cycles = 4'd4;
        8'h6E: base_cycles = 4'd6;
        8'h70: base_cycles = 4'd2;
        8'h71: base_cycles = 4'd5;
        8'h75: base_cycles = 4'd4;
        8'h76: base_cycles = 4'd6;
        8'h78: base_cycles = 4'd2;
        8'h79: base_cycles = 4'd4;
        8'h7D: base_cycles = 4'd4;
        8'h7E: base_cycles = 4'd7;
        8'h81: base_cycles = 4'd6;
        8'h84: base_cycles = 4'd3;
        8'h85: base_cycles = 4'd3;
        8'h86: base_cycles = 4'd3;
        8'h88: base_cycles = 4'd2;
        8'h8A: base_cycles = 4'd2;
        8'h8C: base_cycles = 4'd4;
        8'h8D: base_cycles = 4'd4;
        8'h8E: base_cycles = 4'd4;
        8'h90: base_cycles = 4'd2;
        8'h91: base_cycles = 4'd6;
        8'h94: base_cycles = 4'd4;
        8'h95: base_cycles = 4'd4;
        8'h96: base_cycles = 4'd4;
        8'h98: base_cycles = 4'd2;
        8'h99: base_cycles = 4'd5;
        8'h9A: base_cycles = 4'd2;
        8'h9D: base_cycles = 4'd5;
        8'hA0: base_cycles = 4'd2;
        8'hA1: base_cycles = 4'd6;
        8'hA2: base_cycles = 4'd2;
        8'hA4: base_cycles = 4'd3;
        8'hA5: base_cycles = 4'd3;
        8'hA6: base_cycles = 4'd3;
        8'hA8: base_cycles = 4'd2;
        8'hA9: base_cycles = 4'd2;
        8'hAA: base_cycles = 4'd2;
        8'hAC: base_cycles = 4'd4;
        8'hAD: base_cycles = 4'd4;
        8'hAE: base_cycles = 4'd4;
        8'hB0: base_cycles = 4'd2;
        8'hB1: base_cycles = 4'd5;
        8'hB4: base_cycles = 4'd4;
        8'hB5: base_cycles = 4'd4;
        8'hB6: base_cycles = 4'd4;
        8'hB8: base_cycles = 4'd2;
        8'hB9: base_cycles = 4'd4;
        8'hBA: base_cycles = 4'd2;
        8'hBC: base_cycles = 4'd4;
        8'hBD: base_cycles = 4'd4;
        8'hBE: base_cycles = 4'd4;
        8'hC0: base_cycles = 4'd2;
        8'hC1: base_cycles = 4'd6;
        8'hC4: base_cycles = 4'd3;
        8'hC5: base_cycles = 4'd3;
        8'hC6: base_cycles = 4'd5;
        8'hC8: base_cycles = 4'd2;
        8'hC9: base_cycles = 4'd2;
        8'hCA: base_cycles = 4'd2;
        8'hCC: base_cycles = 4'd4;
        8'hCD: base_cycles = 4'd4;
        8'hCE: base_cycles = 4'd6;
        8'hD0: base_cycles = 4'd2;
        8'hD1: base_cycles = 4'd5;
        8'hD5: base_cycles = 4'd4;
        8'hD6: base_cycles = 4'd6;
        8'hD8: base_cycles = 4'd2;
        8'hD9: base_cycles = 4'd4;
        8'hDD: base_cycles = 4'd4;
        8'hDE: base_cycles = 4'd7;
        8'hE0: base_cycles = 4'd2;
        8'hE1: base_cycles = 4'd6;
        8'hE4: base_cycles = 4'd3;
        8'hE5: base_cycles = 4'd3;
        8'hE6: base_cycles = 4'd5;
        8'hE8: base_cycles = 4'd2;
        8'hE9: base_cycles = 4'd2;
        8'hEA: base_cycles = 4'd2;
        8'hEC: base_cycles = 4'd4;
        8'hED: base_cycles = 4'd4;
        8'hEE: base_cycles = 4'd6;
        8'hF0: base_cycles = 4'd2;
        8'hF1: base_cycles = 4'd5;
        8'hF5: base_cycles = 4'd4;
        8'hF6: base_cycles = 4'd6;
        8'hF8: base_cycles = 4'd2;
        8'hF9: base_cycles = 4'd4;
        8'hFD: base_cycles = 4'd4;
        8'hFE: base_cycles = 4'd7;
        default: base_cycles = 4'd0;   // undocumented
    endcase
endfunction

function [1:0] extra_cycles(input [7:0] op);
    case (op)
        8'h10: extra_cycles = 2'd2;
        8'h11: extra_cycles = 2'd1;
        8'h19: extra_cycles = 2'd1;
        8'h1D: extra_cycles = 2'd1;
        8'h30: extra_cycles = 2'd2;
        8'h31: extra_cycles = 2'd1;
        8'h39: extra_cycles = 2'd1;
        8'h3D: extra_cycles = 2'd1;
        8'h50: extra_cycles = 2'd2;
        8'h51: extra_cycles = 2'd1;
        8'h59: extra_cycles = 2'd1;
        8'h5D: extra_cycles = 2'd1;
        8'h70: extra_cycles = 2'd2;
        8'h71: extra_cycles = 2'd1;
        8'h79: extra_cycles = 2'd1;
        8'h7D: extra_cycles = 2'd1;
        8'h90: extra_cycles = 2'd2;
        8'hB0: extra_cycles = 2'd2;
        8'hB1: extra_cycles = 2'd1;
        8'hB9: extra_cycles = 2'd1;
        8'hBC: extra_cycles = 2'd1;
        8'hBD: extra_cycles = 2'd1;
        8'hBE: extra_cycles = 2'd1;
        8'hD0: extra_cycles = 2'd2;
        8'hD1: extra_cycles = 2'd1;
        8'hD9: extra_cycles = 2'd1;
        8'hDD: extra_cycles = 2'd1;
        8'hF0: extra_cycles = 2'd2;
        8'hF1: extra_cycles = 2'd1;
        8'hF9: extra_cycles = 2'd1;
        8'hFD: extra_cycles = 2'd1;
        default: extra_cycles = 2'd0;
    endcase
endfunction

task disasm(input [15:0] at, output [8*9-1:0] bytes, output [8*16-1:0] text);
    reg [7:0] op, b1, b2;
    begin
        op = mem[at];  b1 = mem[at + 16'd1];  b2 = mem[at + 16'd2];
        case (op)
            8'h00: begin $sformat(bytes, "%h", op); $sformat(text, "BRK"); end
            8'h01: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ORA ($%h,X)", b1); end
            8'h05: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ORA $%h", b1); end
            8'h06: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ASL $%h", b1); end
            8'h08: begin $sformat(bytes, "%h", op); $sformat(text, "PHP"); end
            8'h09: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ORA #$%h", b1); end
            8'h0A: begin $sformat(bytes, "%h", op); $sformat(text, "ASL A"); end
            8'h0D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ORA $%h%h", b2, b1); end
            8'h0E: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ASL $%h%h", b2, b1); end
            8'h10: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BPL $%h", at + 16'd2 + {{8{b1[7]}}, b1}); end
            8'h11: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ORA ($%h),Y", b1); end
            8'h15: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ORA $%h,X", b1); end
            8'h16: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ASL $%h,X", b1); end
            8'h18: begin $sformat(bytes, "%h", op); $sformat(text, "CLC"); end
            8'h19: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ORA $%h%h,Y", b2, b1); end
            8'h1D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ORA $%h%h,X", b2, b1); end
            8'h1E: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ASL $%h%h,X", b2, b1); end
            8'h20: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "JSR $%h%h", b2, b1); end
            8'h21: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "AND ($%h,X)", b1); end
            8'h24: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BIT $%h", b1); end
            8'h25: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "AND $%h", b1); end
            8'h26: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ROL $%h", b1); end
            8'h28: begin $sformat(bytes, "%h", op); $sformat(text, "PLP"); end
            8'h29: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "AND #$%h", b1); end
            8'h2A: begin $sformat(bytes, "%h", op); $sformat(text, "ROL A"); end
            8'h2C: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "BIT $%h%h", b2, b1); end
            8'h2D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "AND $%h%h", b2, b1); end
            8'h2E: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ROL $%h%h", b2, b1); end
            8'h30: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BMI $%h", at + 16'd2 + {{8{b1[7]}}, b1}); end
            8'h31: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "AND ($%h),Y", b1); end
            8'h35: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "AND $%h,X", b1); end
            8'h36: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ROL $%h,X", b1); end
            8'h38: begin $sformat(bytes, "%h", op); $sformat(text, "SEC"); end
            8'h39: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "AND $%h%h,Y", b2, b1); end
            8'h3D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "AND $%h%h,X", b2, b1); end
            8'h3E: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ROL $%h%h,X", b2, b1); end
            8'h40: begin $sformat(bytes, "%h", op); $sformat(text, "RTI"); end
            8'h41: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "EOR ($%h,X)", b1); end
            8'h45: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "EOR $%h", b1); end
            8'h46: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LSR $%h", b1); end
            8'h48: begin $sformat(bytes, "%h", op); $sformat(text, "PHA"); end
            8'h49: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "EOR #$%h", b1); end
            8'h4A: begin $sformat(bytes, "%h", op); $sformat(text, "LSR A"); end
            8'h4C: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "JMP $%h%h", b2, b1); end
            8'h4D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "EOR $%h%h", b2, b1); end
            8'h4E: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LSR $%h%h", b2, b1); end
            8'h50: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BVC $%h", at + 16'd2 + {{8{b1[7]}}, b1}); end
            8'h51: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "EOR ($%h),Y", b1); end
            8'h55: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "EOR $%h,X", b1); end
            8'h56: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LSR $%h,X", b1); end
            8'h58: begin $sformat(bytes, "%h", op); $sformat(text, "CLI"); end
            8'h59: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "EOR $%h%h,Y", b2, b1); end
            8'h5D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "EOR $%h%h,X", b2, b1); end
            8'h5E: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LSR $%h%h,X", b2, b1); end
            8'h60: begin $sformat(bytes, "%h", op); $sformat(text, "RTS"); end
            8'h61: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ADC ($%h,X)", b1); end
            8'h65: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ADC $%h", b1); end
            8'h66: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ROR $%h", b1); end
            8'h68: begin $sformat(bytes, "%h", op); $sformat(text, "PLA"); end
            8'h69: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ADC #$%h", b1); end
            8'h6A: begin $sformat(bytes, "%h", op); $sformat(text, "ROR A"); end
            8'h6C: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "JMP ($%h%h)", b2, b1); end
            8'h6D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ADC $%h%h", b2, b1); end
            8'h6E: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ROR $%h%h", b2, b1); end
            8'h70: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BVS $%h", at + 16'd2 + {{8{b1[7]}}, b1}); end
            8'h71: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ADC ($%h),Y", b1); end
            8'h75: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ADC $%h,X", b1); end
            8'h76: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "ROR $%h,X", b1); end
            8'h78: begin $sformat(bytes, "%h", op); $sformat(text, "SEI"); end
            8'h79: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ADC $%h%h,Y", b2, b1); end
            8'h7D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ADC $%h%h,X", b2, b1); end
            8'h7E: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "ROR $%h%h,X", b2, b1); end
            8'h81: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "STA ($%h,X)", b1); end
            8'h84: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "STY $%h", b1); end
            8'h85: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "STA $%h", b1); end
            8'h86: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "STX $%h", b1); end
            8'h88: begin $sformat(bytes, "%h", op); $sformat(text, "DEY"); end
            8'h8A: begin $sformat(bytes, "%h", op); $sformat(text, "TXA"); end
            8'h8C: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "STY $%h%h", b2, b1); end
            8'h8D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "STA $%h%h", b2, b1); end
            8'h8E: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "STX $%h%h", b2, b1); end
            8'h90: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BCC $%h", at + 16'd2 + {{8{b1[7]}}, b1}); end
            8'h91: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "STA ($%h),Y", b1); end
            8'h94: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "STY $%h,X", b1); end
            8'h95: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "STA $%h,X", b1); end
            8'h96: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "STX $%h,Y", b1); end
            8'h98: begin $sformat(bytes, "%h", op); $sformat(text, "TYA"); end
            8'h99: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "STA $%h%h,Y", b2, b1); end
            8'h9A: begin $sformat(bytes, "%h", op); $sformat(text, "TXS"); end
            8'h9D: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "STA $%h%h,X", b2, b1); end
            8'hA0: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDY #$%h", b1); end
            8'hA1: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDA ($%h,X)", b1); end
            8'hA2: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDX #$%h", b1); end
            8'hA4: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDY $%h", b1); end
            8'hA5: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDA $%h", b1); end
            8'hA6: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDX $%h", b1); end
            8'hA8: begin $sformat(bytes, "%h", op); $sformat(text, "TAY"); end
            8'hA9: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDA #$%h", b1); end
            8'hAA: begin $sformat(bytes, "%h", op); $sformat(text, "TAX"); end
            8'hAC: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LDY $%h%h", b2, b1); end
            8'hAD: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LDA $%h%h", b2, b1); end
            8'hAE: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LDX $%h%h", b2, b1); end
            8'hB0: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BCS $%h", at + 16'd2 + {{8{b1[7]}}, b1}); end
            8'hB1: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDA ($%h),Y", b1); end
            8'hB4: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDY $%h,X", b1); end
            8'hB5: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDA $%h,X", b1); end
            8'hB6: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "LDX $%h,Y", b1); end
            8'hB8: begin $sformat(bytes, "%h", op); $sformat(text, "CLV"); end
            8'hB9: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LDA $%h%h,Y", b2, b1); end
            8'hBA: begin $sformat(bytes, "%h", op); $sformat(text, "TSX"); end
            8'hBC: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LDY $%h%h,X", b2, b1); end
            8'hBD: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LDA $%h%h,X", b2, b1); end
            8'hBE: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "LDX $%h%h,Y", b2, b1); end
            8'hC0: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CPY #$%h", b1); end
            8'hC1: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CMP ($%h,X)", b1); end
            8'hC4: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CPY $%h", b1); end
            8'hC5: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CMP $%h", b1); end
            8'hC6: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "DEC $%h", b1); end
            8'hC8: begin $sformat(bytes, "%h", op); $sformat(text, "INY"); end
            8'hC9: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CMP #$%h", b1); end
            8'hCA: begin $sformat(bytes, "%h", op); $sformat(text, "DEX"); end
            8'hCC: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "CPY $%h%h", b2, b1); end
            8'hCD: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "CMP $%h%h", b2, b1); end
            8'hCE: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "DEC $%h%h", b2, b1); end
            8'hD0: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BNE $%h", at + 16'd2 + {{8{b1[7]}}, b1}); end
            8'hD1: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CMP ($%h),Y", b1); end
            8'hD5: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CMP $%h,X", b1); end
            8'hD6: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "DEC $%h,X", b1); end
            8'hD8: begin $sformat(bytes, "%h", op); $sformat(text, "CLD"); end
            8'hD9: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "CMP $%h%h,Y", b2, b1); end
            8'hDD: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "CMP $%h%h,X", b2, b1); end
            8'hDE: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "DEC $%h%h,X", b2, b1); end
            8'hE0: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CPX #$%h", b1); end
            8'hE1: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "SBC ($%h,X)", b1); end
            8'hE4: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "CPX $%h", b1); end
            8'hE5: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "SBC $%h", b1); end
            8'hE6: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "INC $%h", b1); end
            8'hE8: begin $sformat(bytes, "%h", op); $sformat(text, "INX"); end
            8'hE9: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "SBC #$%h", b1); end
            8'hEA: begin $sformat(bytes, "%h", op); $sformat(text, "NOP"); end
            8'hEC: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "CPX $%h%h", b2, b1); end
            8'hED: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "SBC $%h%h", b2, b1); end
            8'hEE: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "INC $%h%h", b2, b1); end
            8'hF0: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "BEQ $%h", at + 16'd2 + {{8{b1[7]}}, b1}); end
            8'hF1: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "SBC ($%h),Y", b1); end
            8'hF5: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "SBC $%h,X", b1); end
            8'hF6: begin $sformat(bytes, "%h %h", op, b1); $sformat(text, "INC $%h,X", b1); end
            8'hF8: begin $sformat(bytes, "%h", op); $sformat(text, "SED"); end
            8'hF9: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "SBC $%h%h,Y", b2, b1); end
            8'hFD: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "SBC $%h%h,X", b2, b1); end
            8'hFE: begin $sformat(bytes, "%h %h %h", op, b1, b2); $sformat(text, "INC $%h%h,X", b2, b1); end
            default: begin $sformat(bytes, "%h", op); text = "???"; end
        endcase
    end
endtask

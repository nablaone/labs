# Opcode tables for 13-6502-full. Two hand-typed tables, cross-checked:
#
#   python3 opcodes.py vh     > opcodes.vh   (clock counts + disassembler, for the testbenches)
#   python3 opcodes.py decode                (the decode table pasted into cpu6502.v)
#
#   OPS:    opcode -> (mnemonic, addressing mode)   (6502 reference)
#   CYCLES: opcode -> base clocks, '+' = +1 on page cross, 'b' = branch (+1 taken, +1 cross)
import sys
groups = {
 'ADC': dict(imm=0x69, zp=0x65, zpx=0x75, abs=0x6D, absx=0x7D, absy=0x79, indx=0x61, indy=0x71),
 'AND': dict(imm=0x29, zp=0x25, zpx=0x35, abs=0x2D, absx=0x3D, absy=0x39, indx=0x21, indy=0x31),
 'ASL': dict(acc=0x0A, zp=0x06, zpx=0x16, abs=0x0E, absx=0x1E),
 'BIT': dict(zp=0x24, abs=0x2C),
 'CMP': dict(imm=0xC9, zp=0xC5, zpx=0xD5, abs=0xCD, absx=0xDD, absy=0xD9, indx=0xC1, indy=0xD1),
 'CPX': dict(imm=0xE0, zp=0xE4, abs=0xEC),
 'CPY': dict(imm=0xC0, zp=0xC4, abs=0xCC),
 'DEC': dict(zp=0xC6, zpx=0xD6, abs=0xCE, absx=0xDE),
 'EOR': dict(imm=0x49, zp=0x45, zpx=0x55, abs=0x4D, absx=0x5D, absy=0x59, indx=0x41, indy=0x51),
 'INC': dict(zp=0xE6, zpx=0xF6, abs=0xEE, absx=0xFE),
 'LDA': dict(imm=0xA9, zp=0xA5, zpx=0xB5, abs=0xAD, absx=0xBD, absy=0xB9, indx=0xA1, indy=0xB1),
 'LDX': dict(imm=0xA2, zp=0xA6, zpy=0xB6, abs=0xAE, absy=0xBE),
 'LDY': dict(imm=0xA0, zp=0xA4, zpx=0xB4, abs=0xAC, absx=0xBC),
 'LSR': dict(acc=0x4A, zp=0x46, zpx=0x56, abs=0x4E, absx=0x5E),
 'ORA': dict(imm=0x09, zp=0x05, zpx=0x15, abs=0x0D, absx=0x1D, absy=0x19, indx=0x01, indy=0x11),
 'ROL': dict(acc=0x2A, zp=0x26, zpx=0x36, abs=0x2E, absx=0x3E),
 'ROR': dict(acc=0x6A, zp=0x66, zpx=0x76, abs=0x6E, absx=0x7E),
 'SBC': dict(imm=0xE9, zp=0xE5, zpx=0xF5, abs=0xED, absx=0xFD, absy=0xF9, indx=0xE1, indy=0xF1),
 'STA': dict(zp=0x85, zpx=0x95, abs=0x8D, absx=0x9D, absy=0x99, indx=0x81, indy=0x91),
 'STX': dict(zp=0x86, zpy=0x96, abs=0x8E),
 'STY': dict(zp=0x84, zpx=0x94, abs=0x8C),
 'JMP': dict(jmp=0x4C, jmpi=0x6C),
}
single = {
 'BPL':(0x10,'rel'),'BMI':(0x30,'rel'),'BVC':(0x50,'rel'),'BVS':(0x70,'rel'),
 'BCC':(0x90,'rel'),'BCS':(0xB0,'rel'),'BNE':(0xD0,'rel'),'BEQ':(0xF0,'rel'),
 'BRK':(0x00,'brk'),'JSR':(0x20,'jsr'),'RTS':(0x60,'rts'),'RTI':(0x40,'rti'),
 'PHA':(0x48,'push'),'PHP':(0x08,'push'),'PLA':(0x68,'pull'),'PLP':(0x28,'pull'),
 'CLC':(0x18,'imp'),'SEC':(0x38,'imp'),'CLI':(0x58,'imp'),'SEI':(0x78,'imp'),
 'CLV':(0xB8,'imp'),'CLD':(0xD8,'imp'),'SED':(0xF8,'imp'),'NOP':(0xEA,'imp'),
 'INX':(0xE8,'imp'),'INY':(0xC8,'imp'),'DEX':(0xCA,'imp'),'DEY':(0x88,'imp'),
 'TAX':(0xAA,'imp'),'TAY':(0xA8,'imp'),'TXA':(0x8A,'imp'),'TYA':(0x98,'imp'),
 'TSX':(0xBA,'imp'),'TXS':(0x9A,'imp'),
}
OPS = {}
for m, modes in groups.items():
    for mode, oc in modes.items():
        assert oc not in OPS, hex(oc); OPS[oc] = (m, mode)
for m, (oc, mode) in single.items():
    assert oc not in OPS, hex(oc); OPS[oc] = (m, mode)

CYC_ROWS = """
00:7 01:6 05:3 06:5 08:3 09:2 0A:2 0D:4 0E:6
10:2b 11:5+ 15:4 16:6 18:2 19:4+ 1D:4+ 1E:7
20:6 21:6 24:3 25:3 26:5 28:4 29:2 2A:2 2C:4 2D:4 2E:6
30:2b 31:5+ 35:4 36:6 38:2 39:4+ 3D:4+ 3E:7
40:6 41:6 45:3 46:5 48:3 49:2 4A:2 4C:3 4D:4 4E:6
50:2b 51:5+ 55:4 56:6 58:2 59:4+ 5D:4+ 5E:7
60:6 61:6 65:3 66:5 68:4 69:2 6A:2 6C:5 6D:4 6E:6
70:2b 71:5+ 75:4 76:6 78:2 79:4+ 7D:4+ 7E:7
81:6 84:3 85:3 86:3 88:2 8A:2 8C:4 8D:4 8E:4
90:2b 91:6 94:4 95:4 96:4 98:2 99:5 9A:2 9D:5
A0:2 A1:6 A2:2 A4:3 A5:3 A6:3 A8:2 A9:2 AA:2 AC:4 AD:4 AE:4
B0:2b B1:5+ B4:4 B5:4 B6:4 B8:2 B9:4+ BA:2 BC:4+ BD:4+ BE:4+
C0:2 C1:6 C4:3 C5:3 C6:5 C8:2 C9:2 CA:2 CC:4 CD:4 CE:6
D0:2b D1:5+ D5:4 D6:6 D8:2 D9:4+ DD:4+ DE:7
E0:2 E1:6 E4:3 E5:3 E6:5 E8:2 E9:2 EA:2 EC:4 ED:4 EE:6
F0:2b F1:5+ F5:4 F6:6 F8:2 F9:4+ FD:4+ FE:7
"""
CYC = {}
for tok in CYC_ROWS.split():
    k, v = tok.split(':'); CYC[int(k, 16)] = (int(v[0]), {'': 0, '+': 1, 'b': 2}[v[1:]])
assert len(OPS) == 151, len(OPS)
assert set(OPS) == set(CYC), sorted(set(OPS) ^ set(CYC))

MODE = dict(imp='M_IMP', acc='M_IMP', imm='M_IMM', zp='M_ZP', zpx='M_ZPX', zpy='M_ZPY',
            abs='M_ABS', absx='M_ABSX', absy='M_ABSY', indx='M_INDX', indy='M_INDY',
            rel='M_REL', jmp='M_JMP', jmpi='M_JMPI', jsr='M_JSR', rts='M_RTS', rti='M_RTI',
            brk='M_BRK', push='M_PUSH', pull='M_PULL')
def opname(m):
    return 'O_BRANCH' if OPS_MODE.get(m) == 'rel' else 'O_' + m
OPS_MODE = {m: mode for m, mode in OPS.values()}

out = sys.argv[1]
if out == 'decode':
    for oc in sorted(OPS):
        m, mode = OPS[oc]
        op = 'O_BRANCH' if mode == 'rel' else 'O_' + m
        print(f"            8'h{oc:02X}: decode = {{{MODE[mode]+',':7s} {op:8s}}};   // {m} {mode}")
elif out == 'vh':
    fmt = dict(imp=('', 1), acc=('A', 1), imm=('#$%h', 2), zp=('$%h', 2), zpx=('$%h,X', 2),
               zpy=('$%h,Y', 2), abs=('$%h%h', 3), absx=('$%h%h,X', 3), absy=('$%h%h,Y', 3),
               indx=('($%h,X)', 2), indy=('($%h),Y', 2), rel=('$%h', 2), jmp=('$%h%h', 3),
               jmpi=('($%h%h)', 3), jsr=('$%h%h', 3), rts=('', 1), rti=('', 1), brk=('', 1),
               push=('', 1), pull=('', 1))
    print("// Generated: the documented 6502 opcodes, for the testbenches.")
    print("// Needs a 'mem' array in the including module.\n")
    print("// Reference clock counts: base, and how many extra clocks may be added")
    print("// (1: page crossed by an indexed read; 2: branch taken, + page crossed).")
    print("function [3:0] base_cycles(input [7:0] op);")
    print("    case (op)")
    for oc in sorted(CYC):
        print(f"        8'h{oc:02X}: base_cycles = 4'd{CYC[oc][0]};")
    print("        default: base_cycles = 4'd0;   // undocumented")
    print("    endcase\nendfunction\n")
    print("function [1:0] extra_cycles(input [7:0] op);")
    print("    case (op)")
    for oc in sorted(CYC):
        if CYC[oc][1]: print(f"        8'h{oc:02X}: extra_cycles = 2'd{CYC[oc][1]};")
    print("        default: extra_cycles = 2'd0;")
    print("    endcase\nendfunction\n")
    print("task disasm(input [15:0] at, output [8*9-1:0] bytes, output [8*16-1:0] text);")
    print("    reg [7:0] op, b1, b2;")
    print("    begin")
    print("        op = mem[at];  b1 = mem[at + 16'd1];  b2 = mem[at + 16'd2];")
    print("        case (op)")
    for oc in sorted(OPS):
        m, mode = OPS[oc]
        f, n = fmt[mode]
        bargs = {1: '"%h", op', 2: '"%h %h", op, b1', 3: '"%h %h %h", op, b1, b2'}[n]
        if mode == 'rel':
            targs = f'"{m} {f}", at + 16\'d2 + {{{{8{{b1[7]}}}}, b1}}'
        elif n == 3:
            targs = f'"{m} {f}", b2, b1'
        elif n == 2:
            targs = f'"{m} {f}", b1'
        else:
            targs = f'"{m}{(" " + f) if f else ""}"'
        print(f"            8'h{oc:02X}: begin $sformat(bytes, {bargs}); $sformat(text, {targs}); end")
    print('            default: begin $sformat(bytes, "%h", op); text = "???"; end')
    print("        endcase\n    end\nendtask")

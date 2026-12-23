`default_nettype none
`timescale 1ns/1ps

// A complete NMOS 6502: all 151 documented opcodes, all 13 addressing modes,
// decimal mode, IRQ and NMI. Clock counts match the real chip, including the
// extra clock for a page crossing and the dummy reads and writes. Undocumented
// opcodes stop the CPU (JAM).
//
// Same shape as 12-6502-cpu, grown up:
//
//   DECODE     IR -> (addressing mode, operation): one table, 151 lines.
//   SEQUENCER  the addressing mode decides what each clock T1, T2, ... does:
//              which address goes out, which latch catches the data byte.
//              Every instruction with the same mode runs the same steps.
//   EXECUTE    in the clock that reaches the operand, the operation decides
//              what the ALU does and which register and flags load.
//
// Clock-by-clock, per addressing mode (R = read, W = write, A = access):
//   implied    FETCH T1(execute)                                     2
//   immediate  FETCH T1(R operand, execute)                          2
//   zp         FETCH T1(R adl) A                                     3
//   zp,X       FETCH T1(R adl) T2(adl+X) A                           4
//   abs        FETCH T1(R adl) T2(R adh) A                           4
//   abs,X      FETCH T1 T2(R adh, adl+X) T3(R, maybe done) A         4 (+1)
//   (zp,X)     FETCH T1(R ptr) T2(ptr+X) T3(R adl) T4(R adh) A       6
//   (zp),Y     FETCH T1(R ptr) T2(R adl) T3(R adh, adl+Y) T4 A       5 (+1)
//   read-modify-write adds 2 clocks: write the old value, write the new
//   (the real chip's double write), stores always take the "+1".
//
// Interrupts: before fetching an opcode the CPU checks NMI (an edge) and IRQ
// (a level, ignored when I = 1). If one is pending, it fetches nothing and
// forces BRK ($00) into IR instead, exactly as the real chip does; the BRK
// sequence then pushes PC and P (with B = 0, so the handler can tell an
// interrupt from a BRK instruction) and jumps through the vector:
//   $FFFA NMI     $FFFC reset     $FFFE IRQ and BRK
//
// Real pins IRQ and NMI are active-low; here irq and nmi are active-high.
// Reset takes 2 clocks here, 7 on the real chip.
//
// RDY (added in 14-6502-soc): while rdy = 0 the CPU freezes - the bus address,
// data and write strobe stay as they are, and nothing changes inside. That is
// how a slow memory or device makes the CPU wait. (The NMOS 6502's RDY only
// stops reads; the 65C02's stops writes too, as here.)
module cpu6502 (
    input  wire        clk,
    input  wire        rst,
    input  wire        irq,         // interrupt request: level, masked by I
    input  wire        nmi,         // non-maskable interrupt: rising edge
    input  wire        rdy,         // 1 = this bus cycle completes on the next clock edge
    input  wire [7:0]  core_id,     // which core this is: wired to a constant (17-6502-dual)
    output reg  [15:0] addr,
    input  wire [7:0]  data_in,
    output reg  [7:0]  data_out,
    output reg         we,          // write data_out to addr on this clock
    output reg         sync,        // this clock fetches an opcode
    output wire        waiting,     // asleep in WAI or TAKE: no bus access
    input  wire        wake,        // asleep in TAKE: another master has just written to addr
    output wire        lock         // this access and the next belong together (read-modify-write)
);
    // --- addressing modes ---
    localparam [4:0] M_IMP = 5'd0,  M_IMM = 5'd1,  M_ZP = 5'd2,    M_ZPX = 5'd3,   M_ZPY = 5'd4,
                     M_ABS = 5'd5,  M_ABSX = 5'd6, M_ABSY = 5'd7,  M_INDX = 5'd8,  M_INDY = 5'd9,
                     M_REL = 5'd10, M_JMP = 5'd11, M_JMPI = 5'd12, M_JSR = 5'd13,  M_RTS = 5'd14,
                     M_RTI = 5'd15, M_BRK = 5'd16, M_PUSH = 5'd17, M_PULL = 5'd18, M_JAM = 5'd19,
                     M_WAI = 5'd20;
    // --- operations ---
    localparam [5:0] O_LDA = 6'd0,  O_LDX = 6'd1,  O_LDY = 6'd2,  O_STA = 6'd3,  O_STX = 6'd4,
                     O_STY = 6'd5,  O_ADC = 6'd6,  O_SBC = 6'd7,  O_AND = 6'd8,  O_ORA = 6'd9,
                     O_EOR = 6'd10, O_CMP = 6'd11, O_CPX = 6'd12, O_CPY = 6'd13, O_BIT = 6'd14,
                     O_ASL = 6'd15, O_LSR = 6'd16, O_ROL = 6'd17, O_ROR = 6'd18, O_INC = 6'd19,
                     O_DEC = 6'd20, O_INX = 6'd21, O_INY = 6'd22, O_DEX = 6'd23, O_DEY = 6'd24,
                     O_TAX = 6'd25, O_TAY = 6'd26, O_TXA = 6'd27, O_TYA = 6'd28, O_TSX = 6'd29,
                     O_TXS = 6'd30, O_CLC = 6'd31, O_SEC = 6'd32, O_CLI = 6'd33, O_SEI = 6'd34,
                     O_CLV = 6'd35, O_CLD = 6'd36, O_SED = 6'd37, O_NOP = 6'd38, O_PHA = 6'd39,
                     O_PHP = 6'd40, O_PLA = 6'd41, O_PLP = 6'd42, O_BRANCH = 6'd43, O_JMP = 6'd44,
                     O_JSR = 6'd45, O_RTS = 6'd46, O_RTI = 6'd47, O_BRK = 6'd48,
                     O_CID = 6'd49, O_TAKE = 6'd50;   // not a 6502 instruction: added in 17-6502-dual
    // --- states: which clock of the instruction ---
    localparam [3:0] S_RST0 = 4'd0, S_RST1 = 4'd1, S_FETCH = 4'd2, S_T1 = 4'd3, S_T2 = 4'd4,
                     S_T3 = 4'd5,   S_T4 = 4'd6,   S_T5 = 4'd7,    S_T6 = 4'd8, S_ACC = 4'd9,
                     S_RMW1 = 4'd10, S_RMW2 = 4'd11, S_JAM = 4'd12, S_WAI = 4'd13, S_TAKE = 4'd14;
    // --- ALU operations (as in alu6502.v) ---
    localparam [3:0] OP_ADC = 4'd0, OP_SBC = 4'd1, OP_CMP = 4'd2, OP_AND = 4'd3, OP_ORA = 4'd4,
                     OP_EOR = 4'd5, OP_ASL = 4'd6, OP_LSR = 4'd7, OP_ROL = 4'd8, OP_ROR = 4'd9;
    // --- flag masks, bit layout of P: N V - B D I Z C ---
    localparam [7:0] F_N = 8'h80, F_V = 8'h40, F_D = 8'h08, F_I = 8'h04, F_Z = 8'h02, F_C = 8'h01,
                     NZ = F_N | F_Z, NZC = NZ | F_C, NVZ = NZ | F_V, NVZC = NZC | F_V;
    // --- interrupt kinds ---
    localparam [1:0] K_NONE = 2'd0, K_IRQ = 2'd1, K_NMI = 2'd2;

    // =========================================================================
    // DECODE: opcode -> {addressing mode, operation}
    // =========================================================================
    function [10:0] decode(input [7:0] opcode);
        case (opcode)
            8'h00: decode = {M_BRK,  O_BRK   };   // BRK brk
            8'h01: decode = {M_INDX, O_ORA   };   // ORA indx
            8'h05: decode = {M_ZP,   O_ORA   };   // ORA zp
            8'h06: decode = {M_ZP,   O_ASL   };   // ASL zp
            8'h08: decode = {M_PUSH, O_PHP   };   // PHP push
            8'h09: decode = {M_IMM,  O_ORA   };   // ORA imm
            8'h0A: decode = {M_IMP,  O_ASL   };   // ASL acc
            8'h0D: decode = {M_ABS,  O_ORA   };   // ORA abs
            8'h0E: decode = {M_ABS,  O_ASL   };   // ASL abs
            8'h10: decode = {M_REL,  O_BRANCH};   // BPL rel
            8'h11: decode = {M_INDY, O_ORA   };   // ORA indy
            8'h15: decode = {M_ZPX,  O_ORA   };   // ORA zpx
            8'h16: decode = {M_ZPX,  O_ASL   };   // ASL zpx
            8'h18: decode = {M_IMP,  O_CLC   };   // CLC imp
            8'h19: decode = {M_ABSY, O_ORA   };   // ORA absy
            8'h1D: decode = {M_ABSX, O_ORA   };   // ORA absx
            8'h1E: decode = {M_ABSX, O_ASL   };   // ASL absx
            8'h20: decode = {M_JSR,  O_JSR   };   // JSR jsr
            8'h21: decode = {M_INDX, O_AND   };   // AND indx
            8'h24: decode = {M_ZP,   O_BIT   };   // BIT zp
            8'h25: decode = {M_ZP,   O_AND   };   // AND zp
            8'h26: decode = {M_ZP,   O_ROL   };   // ROL zp
            8'h28: decode = {M_PULL, O_PLP   };   // PLP pull
            8'h29: decode = {M_IMM,  O_AND   };   // AND imm
            8'h2A: decode = {M_IMP,  O_ROL   };   // ROL acc
            8'h2C: decode = {M_ABS,  O_BIT   };   // BIT abs
            8'h2D: decode = {M_ABS,  O_AND   };   // AND abs
            8'h2E: decode = {M_ABS,  O_ROL   };   // ROL abs
            8'h30: decode = {M_REL,  O_BRANCH};   // BMI rel
            8'h31: decode = {M_INDY, O_AND   };   // AND indy
            8'h35: decode = {M_ZPX,  O_AND   };   // AND zpx
            8'h36: decode = {M_ZPX,  O_ROL   };   // ROL zpx
            8'h38: decode = {M_IMP,  O_SEC   };   // SEC imp
            8'h39: decode = {M_ABSY, O_AND   };   // AND absy
            8'h3D: decode = {M_ABSX, O_AND   };   // AND absx
            8'h3E: decode = {M_ABSX, O_ROL   };   // ROL absx
            8'h40: decode = {M_RTI,  O_RTI   };   // RTI rti
            8'h41: decode = {M_INDX, O_EOR   };   // EOR indx
            8'h45: decode = {M_ZP,   O_EOR   };   // EOR zp
            8'h46: decode = {M_ZP,   O_LSR   };   // LSR zp
            8'h48: decode = {M_PUSH, O_PHA   };   // PHA push
            8'h49: decode = {M_IMM,  O_EOR   };   // EOR imm
            8'h4A: decode = {M_IMP,  O_LSR   };   // LSR acc
            8'h4C: decode = {M_JMP,  O_JMP   };   // JMP jmp
            8'h4D: decode = {M_ABS,  O_EOR   };   // EOR abs
            8'h4E: decode = {M_ABS,  O_LSR   };   // LSR abs
            8'h50: decode = {M_REL,  O_BRANCH};   // BVC rel
            8'h51: decode = {M_INDY, O_EOR   };   // EOR indy
            8'h55: decode = {M_ZPX,  O_EOR   };   // EOR zpx
            8'h56: decode = {M_ZPX,  O_LSR   };   // LSR zpx
            8'h58: decode = {M_IMP,  O_CLI   };   // CLI imp
            8'h59: decode = {M_ABSY, O_EOR   };   // EOR absy
            8'h5D: decode = {M_ABSX, O_EOR   };   // EOR absx
            8'h5E: decode = {M_ABSX, O_LSR   };   // LSR absx
            8'h60: decode = {M_RTS,  O_RTS   };   // RTS rts
            8'h61: decode = {M_INDX, O_ADC   };   // ADC indx
            8'h65: decode = {M_ZP,   O_ADC   };   // ADC zp
            8'h66: decode = {M_ZP,   O_ROR   };   // ROR zp
            8'h68: decode = {M_PULL, O_PLA   };   // PLA pull
            8'h69: decode = {M_IMM,  O_ADC   };   // ADC imm
            8'h6A: decode = {M_IMP,  O_ROR   };   // ROR acc
            8'h6C: decode = {M_JMPI, O_JMP   };   // JMP jmpi
            8'h6D: decode = {M_ABS,  O_ADC   };   // ADC abs
            8'h6E: decode = {M_ABS,  O_ROR   };   // ROR abs
            8'h70: decode = {M_REL,  O_BRANCH};   // BVS rel
            8'h71: decode = {M_INDY, O_ADC   };   // ADC indy
            8'h75: decode = {M_ZPX,  O_ADC   };   // ADC zpx
            8'h76: decode = {M_ZPX,  O_ROR   };   // ROR zpx
            8'h78: decode = {M_IMP,  O_SEI   };   // SEI imp
            8'h79: decode = {M_ABSY, O_ADC   };   // ADC absy
            8'h7D: decode = {M_ABSX, O_ADC   };   // ADC absx
            8'h7E: decode = {M_ABSX, O_ROR   };   // ROR absx
            8'h81: decode = {M_INDX, O_STA   };   // STA indx
            8'h84: decode = {M_ZP,   O_STY   };   // STY zp
            8'h85: decode = {M_ZP,   O_STA   };   // STA zp
            8'h86: decode = {M_ZP,   O_STX   };   // STX zp
            8'h88: decode = {M_IMP,  O_DEY   };   // DEY imp
            8'h8A: decode = {M_IMP,  O_TXA   };   // TXA imp
            // CID ("core ID"): A = core_id, flags N and Z, 2 cycles - like TXA.
            // Opcode $02 is undocumented on the NMOS 6502 (it jams the CPU), so
            // no existing program uses it. RISC-V reads the same thing with
            // csrr a0, mhartid; ARM with MRC p15 (MPIDR).
            8'h02: decode = {M_IMP,  O_CID   };   // CID imp (new)
            8'h8C: decode = {M_ABS,  O_STY   };   // STY abs
            8'h8D: decode = {M_ABS,  O_STA   };   // STA abs
            8'h8E: decode = {M_ABS,  O_STX   };   // STX abs
            8'h90: decode = {M_REL,  O_BRANCH};   // BCC rel
            8'h91: decode = {M_INDY, O_STA   };   // STA indy
            8'h94: decode = {M_ZPX,  O_STY   };   // STY zpx
            8'h95: decode = {M_ZPX,  O_STA   };   // STA zpx
            8'h96: decode = {M_ZPY,  O_STX   };   // STX zpy
            8'h98: decode = {M_IMP,  O_TYA   };   // TYA imp
            8'h99: decode = {M_ABSY, O_STA   };   // STA absy
            8'h9A: decode = {M_IMP,  O_TXS   };   // TXS imp
            8'h9D: decode = {M_ABSX, O_STA   };   // STA absx
            8'hA0: decode = {M_IMM,  O_LDY   };   // LDY imm
            8'hA1: decode = {M_INDX, O_LDA   };   // LDA indx
            8'hA2: decode = {M_IMM,  O_LDX   };   // LDX imm
            8'hA4: decode = {M_ZP,   O_LDY   };   // LDY zp
            8'hA5: decode = {M_ZP,   O_LDA   };   // LDA zp
            8'hA6: decode = {M_ZP,   O_LDX   };   // LDX zp
            8'hA8: decode = {M_IMP,  O_TAY   };   // TAY imp
            8'hA9: decode = {M_IMM,  O_LDA   };   // LDA imm
            8'hAA: decode = {M_IMP,  O_TAX   };   // TAX imp
            8'hAC: decode = {M_ABS,  O_LDY   };   // LDY abs
            8'hAD: decode = {M_ABS,  O_LDA   };   // LDA abs
            8'hAE: decode = {M_ABS,  O_LDX   };   // LDX abs
            8'hB0: decode = {M_REL,  O_BRANCH};   // BCS rel
            8'hB1: decode = {M_INDY, O_LDA   };   // LDA indy
            8'hB4: decode = {M_ZPX,  O_LDY   };   // LDY zpx
            8'hB5: decode = {M_ZPX,  O_LDA   };   // LDA zpx
            8'hB6: decode = {M_ZPY,  O_LDX   };   // LDX zpy
            8'hB8: decode = {M_IMP,  O_CLV   };   // CLV imp
            8'hB9: decode = {M_ABSY, O_LDA   };   // LDA absy
            8'hBA: decode = {M_IMP,  O_TSX   };   // TSX imp
            8'hBC: decode = {M_ABSX, O_LDY   };   // LDY absx
            8'hBD: decode = {M_ABSX, O_LDA   };   // LDA absx
            8'hBE: decode = {M_ABSY, O_LDX   };   // LDX absy
            8'hC0: decode = {M_IMM,  O_CPY   };   // CPY imm
            8'hC1: decode = {M_INDX, O_CMP   };   // CMP indx
            8'hC4: decode = {M_ZP,   O_CPY   };   // CPY zp
            8'hC5: decode = {M_ZP,   O_CMP   };   // CMP zp
            8'hC6: decode = {M_ZP,   O_DEC   };   // DEC zp
            8'hC8: decode = {M_IMP,  O_INY   };   // INY imp
            8'hC9: decode = {M_IMM,  O_CMP   };   // CMP imm
            8'hCA: decode = {M_IMP,  O_DEX   };   // DEX imp
            8'hCC: decode = {M_ABS,  O_CPY   };   // CPY abs
            8'hCD: decode = {M_ABS,  O_CMP   };   // CMP abs
            8'hCE: decode = {M_ABS,  O_DEC   };   // DEC abs
            8'hD0: decode = {M_REL,  O_BRANCH};   // BNE rel
            8'hD1: decode = {M_INDY, O_CMP   };   // CMP indy
            8'hD5: decode = {M_ZPX,  O_CMP   };   // CMP zpx
            8'hD6: decode = {M_ZPX,  O_DEC   };   // DEC zpx
            8'hD8: decode = {M_IMP,  O_CLD   };   // CLD imp
            8'hD9: decode = {M_ABSY, O_CMP   };   // CMP absy
            8'hDD: decode = {M_ABSX, O_CMP   };   // CMP absx
            8'hDE: decode = {M_ABSX, O_DEC   };   // DEC absx
            8'hE0: decode = {M_IMM,  O_CPX   };   // CPX imm
            8'hE1: decode = {M_INDX, O_SBC   };   // SBC indx
            8'hE4: decode = {M_ZP,   O_CPX   };   // CPX zp
            8'hE5: decode = {M_ZP,   O_SBC   };   // SBC zp
            8'hE6: decode = {M_ZP,   O_INC   };   // INC zp
            8'hE8: decode = {M_IMP,  O_INX   };   // INX imp
            8'hE9: decode = {M_IMM,  O_SBC   };   // SBC imm
            8'hEA: decode = {M_IMP,  O_NOP   };   // NOP imp
            8'hEC: decode = {M_ABS,  O_CPX   };   // CPX abs
            8'hED: decode = {M_ABS,  O_SBC   };   // SBC abs
            8'hEE: decode = {M_ABS,  O_INC   };   // INC abs
            8'hF0: decode = {M_REL,  O_BRANCH};   // BEQ rel
            8'hF1: decode = {M_INDY, O_SBC   };   // SBC indy
            8'hF5: decode = {M_ZPX,  O_SBC   };   // SBC zpx
            8'hF6: decode = {M_ZPX,  O_INC   };   // INC zpx
            // WAI: stop until an interrupt is requested, off the bus. As on the 65C02:
            // with I = 1 it only wakes up and goes on with the next instruction, so
            // SEI / check for work / WAI / CLI can't miss an interrupt in between.
            8'hCB: decode = {M_WAI,  O_NOP   };   // WAI (new)
            // TAKE: take a lock (1 = free, 0 = taken), or sleep until it is free.
            // It is LSR on memory: atomic, C = 1 "it was free, now it is mine". But if
            // it was taken, the CPU goes off the bus and tries again when another
            // master writes to that address. An interrupt ends the wait with C = 0, so
            // the loop is   try: TAKE lock / BCC try   and handlers run in between.
            // Only for shared memory: nobody else can write to $0000-$01FF.
            8'h03: decode = {M_ABS,  O_TAKE  };   // TAKE abs (new)
            8'h13: decode = {M_ABSX, O_TAKE  };   // TAKE absx (new)
            8'hF8: decode = {M_IMP,  O_SED   };   // SED imp
            8'hF9: decode = {M_ABSY, O_SBC   };   // SBC absy
            8'hFD: decode = {M_ABSX, O_SBC   };   // SBC absx
            8'hFE: decode = {M_ABSX, O_INC   };   // INC absx
            default: decode = {M_JAM,  O_NOP   };   // undocumented
        endcase
    endfunction

    reg  [7:0] ir;                                  // the opcode being executed
    wire [4:0] mode;
    wire [5:0] op;
    assign {mode, op} = decode(ir);

    wire is_store = (op == O_STA) || (op == O_STX) || (op == O_STY);
    wire is_rmw   = (op == O_ASL) || (op == O_LSR) || (op == O_ROL) || (op == O_ROR) ||
                    (op == O_INC) || (op == O_DEC) || (op == O_TAKE);           // memory modes; "ASL A" is M_IMP

    // =========================================================================
    // Registers of the control unit
    // =========================================================================
    reg [3:0]  state, next;

    // LOCK (added in 15-6502-dma): a read-modify-write instruction reads the
    // operand (S_ACC), writes it back unchanged (S_RMW1) and writes the result
    // (S_RMW2). lock is high during the first two, so the bus is not given to
    // another master until the last write: the instruction is atomic.
    assign waiting = (state == S_WAI) || (state == S_TAKE);
    assign lock = (state == S_ACC && is_rmw) || (state == S_RMW1);

    reg [7:0]  adl, adh;          // effective address being built; branch offset in adl
    reg [7:0]  ptr;               // zero-page pointer for (zp,X) and (zp),Y
    reg [7:0]  md;                // memory data: RMW value, vector/return address low byte
    reg        page_cross;             // adl + index carried: page crossed
    reg [1:0]  int_kind;          // what this BRK sequence is: BRK, IRQ or NMI
    reg [15:0] vec;               // vector address for the next vector read
    reg        nmi_prev, nmi_pending;

    // =========================================================================
    // Control signals (set by the control unit, used by the datapath)
    // =========================================================================
    localparam [2:0] A_PC = 3'd0, A_EA = 3'd1, A_STACK = 3'd2, A_PTR = 3'd3, A_PTR1 = 3'd4,
                     A_IND1 = 3'd5, A_VEC = 3'd6, A_VEC1 = 3'd7;                     // address bus
    localparam [3:0] DO_A = 4'd0, DO_X = 4'd1, DO_Y = 4'd2, DO_MD = 4'd3, DO_ALU = 4'd4,
                     DO_PCH = 4'd5, DO_PCL = 4'd6, DO_P_B1 = 4'd7, DO_P_B0 = 4'd8;   // data out
    localparam [2:0] D_DATA = 3'd0, D_ALU = 3'd1, D_A = 3'd2, D_X = 3'd3, D_Y = 3'd4,
                     D_SP = 3'd5, D_ID = 3'd6;                                       // register input
    localparam [2:0] P_NZ = 3'd0, P_ALU = 3'd1, P_BIT = 3'd2, P_DATA = 3'd3, P_ZERO = 3'd4,
                     P_ONES = 3'd5;                                                  // flags input
    localparam [1:0] R_A = 2'd0, R_X = 2'd1, R_Y = 2'd2, R_MD = 2'd3;                // ALU input a
    localparam [1:0] C_FLAG = 2'd0, C_0 = 2'd1, C_1 = 2'd2;                          // ALU carry in

    reg  [2:0] addr_sel, din_sel, p_sel;
    reg  [3:0] dout_sel;
    reg  [1:0] alu_a_sel, alu_c_sel;
    reg        alu_b_one, alu_dec;
    reg  [3:0] alu_op;
    reg        pc_inc, pc_load, pc_branch, pc_lo_md;
    reg        load_a, load_x, load_y, load_sp, sp_inc, sp_dec;
    reg  [7:0] p_mask;
    // latch controls
    reg        ir_load, ir_brk, adl_load, adl_index, adh_load, adh_zero, adh_fix;
    reg        ptr_load, ptr_index, md_load, int_check, vec_set;
    // what the execute part should do this clock
    reg        exec_read, exec_store, exec_rmw, exec_imp;

    // =========================================================================
    // DATAPATH: the parts and the muxes between them
    // =========================================================================
    wire [15:0] pc;
    wire [7:0]  a, x, y, sp, p;
    wire [7:0]  alu_result;
    wire        alu_n, alu_v, alu_z, alu_c_out;
    wire [7:0]  alu_flags = {alu_n, alu_v, 4'b0000, alu_z, alu_c_out};

    function [7:0] nz(input [7:0] val);
        nz = {val[7], 5'b00000, (val == 8'd0), 1'b0};
    endfunction

    wire [7:0] index    = (mode == M_ZPY || mode == M_ABSY || mode == M_INDY) ? y : x;
    wire [8:0] adl_sum  = {1'b0, adl} + {1'b0, index};

    wire [7:0] din = (din_sel == D_ALU) ? alu_result : (din_sel == D_A) ? a :
                     (din_sel == D_X)   ? x : (din_sel == D_Y) ? y :
                     (din_sel == D_SP)  ? sp : (din_sel == D_ID) ? core_id : data_in;
    wire [7:0] p_in = (p_sel == P_ALU)  ? alu_flags :
                      (p_sel == P_BIT)  ? {data_in[7], data_in[6], 4'b0000, alu_z, 1'b0} :
                      (p_sel == P_DATA) ? data_in :
                      (p_sel == P_ZERO) ? 8'h00 :
                      (p_sel == P_ONES) ? 8'hFF : nz(din);
    wire [7:0] alu_a = (alu_a_sel == R_X) ? x : (alu_a_sel == R_Y) ? y :
                       (alu_a_sel == R_MD) ? md : a;
    wire [7:0] alu_b = alu_b_one ? 8'd1 : data_in;
    wire       alu_c = (alu_c_sel == C_0) ? 1'b0 : (alu_c_sel == C_1) ? 1'b1 : p[0];

    always @(*)
        case (addr_sel)
            A_EA:    addr = {adh, adl};
            A_STACK: addr = {8'h01, sp};
            A_PTR:   addr = {8'h00, ptr};
            A_PTR1:  addr = {8'h00, ptr + 8'd1};          // wraps inside page zero
            A_IND1:  addr = {adh, adl + 8'd1};            // JMP ($xxFF) bug: wraps in the page
            A_VEC:   addr = vec;
            A_VEC1:  addr = vec + 16'd1;
            default: addr = pc;
        endcase

    always @(*)
        case (dout_sel)
            DO_X:    data_out = x;
            DO_Y:    data_out = y;
            DO_MD:   data_out = md;
            DO_ALU:  data_out = alu_result;
            DO_PCH:  data_out = pc[15:8];
            DO_PCL:  data_out = pc[7:0];
            DO_P_B1: data_out = p;                        // PHP, BRK: B = 1
            DO_P_B0: data_out = p & 8'hEF;                // IRQ, NMI: B = 0
            default: data_out = a;
        endcase

    pc6502   u_pc   (.clk(clk), .inc(pc_inc), .load(pc_load),
                     .load_value({data_in, pc_lo_md ? md : adl}),
                     .branch(pc_branch), .offset(adl), .pc(pc));
    regs6502 u_regs (.clk(clk), .rst(rst), .din(din), .load_a(load_a), .load_x(load_x),
                     .load_y(load_y), .load_sp(load_sp), .sp_inc(sp_inc), .sp_dec(sp_dec),
                     .p_mask(p_mask), .p_in(p_in), .a(a), .x(x), .y(y), .sp(sp), .p(p));
    alu6502  u_alu  (.op(alu_op), .a(alu_a), .b(alu_b), .c_in(alu_c), .v_in(p[6]),
                     .d(alu_dec & p[3]), .result(alu_result), .n_out(alu_n), .v_out(alu_v),
                     .z_out(alu_z), .c_out(alu_c_out));

    // Branches: opcode bits 7-6 pick the flag (N V C Z), bit 5 the value to branch on.
    reg flag_sel;
    always @(*)
        case (ir[7:6])
            2'd0: flag_sel = p[7];                        // BPL BMI
            2'd1: flag_sel = p[6];                        // BVC BVS
            2'd2: flag_sel = p[0];                        // BCC BCS
            default: flag_sel = p[1];                     // BNE BEQ
        endcase
    wire        taken     = (flag_sel == ir[5]);
    // A taken branch crosses a page when adding the offset to PC's low byte
    // carries (forward, offset >= 0) or does not borrow-wrap (backward, < 0).
    wire [8:0]  br_low    = {1'b0, pc[7:0]} + {1'b0, adl};
    wire        br_cross  = br_low[8] ^ adl[7];
    wire        unused_br = &{1'b0, br_low[7:0]};   // only the carry is needed

    wire int_request = nmi_pending || (irq && !p[2]);

    // =========================================================================
    // CONTROL UNIT: reads only registers (state, ir, p, latches) and irq
    // =========================================================================
    always @(*) begin
        // defaults: read at PC, nothing changes, next = FETCH
        addr_sel = A_PC;  dout_sel = DO_A;  we = 1'b0;  sync = 1'b0;
        pc_inc = 1'b0;  pc_load = 1'b0;  pc_branch = 1'b0;  pc_lo_md = 1'b0;
        load_a = 1'b0;  load_x = 1'b0;  load_y = 1'b0;  load_sp = 1'b0;
        sp_inc = 1'b0;  sp_dec = 1'b0;
        din_sel = D_DATA;  p_sel = P_NZ;  p_mask = 8'd0;
        alu_op = OP_ADC;  alu_a_sel = R_A;  alu_b_one = 1'b0;  alu_c_sel = C_FLAG;  alu_dec = 1'b0;
        ir_load = 1'b0;  ir_brk = 1'b0;  adl_load = 1'b0;  adl_index = 1'b0;
        adh_load = 1'b0;  adh_zero = 1'b0;  adh_fix = 1'b0;  ptr_load = 1'b0;  ptr_index = 1'b0;
        md_load = 1'b0;  int_check = 1'b0;  vec_set = 1'b0;
        exec_read = 1'b0;  exec_store = 1'b0;  exec_rmw = 1'b0;  exec_imp = 1'b0;
        next = S_FETCH;

        // ---------------- SEQUENCER ----------------
        case (state)
            S_RST0: begin addr_sel = A_VEC;  md_load = 1'b1; next = S_RST1; end
            S_RST1: begin addr_sel = A_VEC1; pc_load = 1'b1; pc_lo_md = 1'b1; end

            S_FETCH: begin
                sync = 1'b1;  int_check = 1'b1;  next = S_T1;
                if (int_request) ir_brk = 1'b1;                     // hardware interrupt
                else begin ir_load = 1'b1; pc_inc = 1'b1; end
            end

            S_T1: case (mode)
                M_IMP:  exec_imp = 1'b1;                            // dummy read at PC
                M_IMM:  begin pc_inc = 1'b1; exec_read = 1'b1; end
                M_ZP:   begin adl_load = 1'b1; adh_zero = 1'b1; pc_inc = 1'b1; next = S_ACC; end
                M_ZPX, M_ZPY:
                        begin adl_load = 1'b1; adh_zero = 1'b1; pc_inc = 1'b1; next = S_T2; end
                M_ABS, M_ABSX, M_ABSY, M_JMP, M_JMPI, M_JSR:
                        begin adl_load = 1'b1; pc_inc = 1'b1; next = S_T2; end
                M_INDX, M_INDY:
                        begin ptr_load = 1'b1; pc_inc = 1'b1; next = S_T2; end
                M_REL:  begin adl_load = 1'b1; pc_inc = 1'b1; if (taken) next = S_T2; end
                M_RTS, M_RTI, M_PUSH, M_PULL: next = S_T2;          // dummy read at PC
                M_BRK:  begin pc_inc = (int_kind == K_NONE); next = S_T2; end   // BRK skips a byte
                M_WAI:  next = S_WAI;                               // dummy read at PC
                default: next = S_JAM;
            endcase

            S_WAI: if (!irq && !nmi_pending) next = S_WAI;

            S_T2: case (mode)
                M_ZPX, M_ZPY: begin addr_sel = A_EA; adl_index = 1'b1; next = S_ACC; end
                M_ABS:  begin adh_load = 1'b1; pc_inc = 1'b1; next = S_ACC; end
                M_ABSX, M_ABSY:
                        begin adh_load = 1'b1; pc_inc = 1'b1; adl_index = 1'b1; next = S_T3; end
                M_JMP:  pc_load = 1'b1;                             // PC = {data, adl}
                M_JMPI: begin adh_load = 1'b1; next = S_T3; end
                M_INDX: begin addr_sel = A_PTR; ptr_index = 1'b1; next = S_T3; end
                M_INDY: begin addr_sel = A_PTR; adl_load = 1'b1; next = S_T3; end
                M_REL:  begin pc_branch = 1'b1; if (br_cross) next = S_T3; end
                M_JSR:  begin addr_sel = A_STACK; next = S_T3; end
                M_RTS, M_RTI, M_PULL: begin addr_sel = A_STACK; sp_inc = 1'b1; next = S_T3; end
                M_PUSH: begin addr_sel = A_STACK; we = 1'b1; sp_dec = 1'b1;
                              dout_sel = (op == O_PHP) ? DO_P_B1 : DO_A; end
                M_BRK:  begin addr_sel = A_STACK; we = 1'b1; sp_dec = 1'b1; dout_sel = DO_PCH; next = S_T3; end
                default: next = S_JAM;
            endcase

            S_T3: case (mode)
                // indexed: read at the uncorrected address; a read that did not
                // cross a page is done here, everything else fixes adh first
                M_ABSX, M_ABSY: begin
                    addr_sel = A_EA;
                    if (!is_store && !is_rmw && !page_cross) exec_read = 1'b1;
                    else begin adh_fix = 1'b1; next = S_ACC; end
                end
                M_JMPI: begin addr_sel = A_EA; md_load = 1'b1; next = S_T4; end
                M_INDX: begin addr_sel = A_PTR; adl_load = 1'b1; next = S_T4; end
                M_INDY: begin addr_sel = A_PTR1; adh_load = 1'b1; adl_index = 1'b1; next = S_T4; end
                M_REL:  ;                                           // page fix-up clock
                M_JSR:  begin addr_sel = A_STACK; we = 1'b1; sp_dec = 1'b1; dout_sel = DO_PCH; next = S_T4; end
                M_RTS:  begin addr_sel = A_STACK; md_load = 1'b1; sp_inc = 1'b1; next = S_T4; end
                M_RTI:  begin addr_sel = A_STACK; p_sel = P_DATA; p_mask = 8'hFF; sp_inc = 1'b1; next = S_T4; end
                M_PULL: begin
                    addr_sel = A_STACK;
                    if (op == O_PLA) begin load_a = 1'b1; p_mask = NZ; end
                    else begin p_sel = P_DATA; p_mask = 8'hFF; end  // PLP: B and bit 5 not stored
                end
                M_BRK:  begin addr_sel = A_STACK; we = 1'b1; sp_dec = 1'b1; dout_sel = DO_PCL; next = S_T4; end
                default: next = S_JAM;
            endcase

            S_T4: case (mode)
                M_JMPI: begin addr_sel = A_IND1; pc_load = 1'b1; pc_lo_md = 1'b1; end
                M_INDX: begin addr_sel = A_PTR1; adh_load = 1'b1; next = S_ACC; end
                M_INDY: begin
                    addr_sel = A_EA;
                    if (!is_store && !page_cross) exec_read = 1'b1;
                    else begin adh_fix = 1'b1; next = S_ACC; end
                end
                M_JSR:  begin addr_sel = A_STACK; we = 1'b1; sp_dec = 1'b1; dout_sel = DO_PCL; next = S_T5; end
                M_RTS:  begin addr_sel = A_STACK; pc_load = 1'b1; pc_lo_md = 1'b1; next = S_T5; end
                M_RTI:  begin addr_sel = A_STACK; md_load = 1'b1; sp_inc = 1'b1; next = S_T5; end
                M_BRK:  begin
                    addr_sel = A_STACK; we = 1'b1; sp_dec = 1'b1;
                    dout_sel = (int_kind == K_NONE) ? DO_P_B1 : DO_P_B0;
                    p_sel = P_ONES; p_mask = F_I;                   // interrupts off in the handler
                    vec_set = 1'b1; next = S_T5;
                end
                default: next = S_JAM;
            endcase

            S_T5: case (mode)
                M_JSR:  pc_load = 1'b1;                             // read adh at PC: PC = {adh, adl}
                M_RTS:  pc_inc = 1'b1;                              // the pushed address was one short
                M_RTI:  begin addr_sel = A_STACK; pc_load = 1'b1; pc_lo_md = 1'b1; end
                M_BRK:  begin addr_sel = A_VEC; md_load = 1'b1; next = S_T6; end
                default: next = S_JAM;
            endcase

            S_T6: begin addr_sel = A_VEC1; pc_load = 1'b1; pc_lo_md = 1'b1; end   // BRK

            S_ACC: begin
                addr_sel = A_EA;
                if (is_store)    exec_store = 1'b1;
                else if (is_rmw) begin md_load = 1'b1; next = S_RMW1; end
                else             exec_read = 1'b1;
            end
            S_RMW1: begin addr_sel = A_EA; we = 1'b1; dout_sel = DO_MD; next = S_RMW2; end  // old value
            S_RMW2: begin
                addr_sel = A_EA; exec_rmw = 1'b1;
                if (op == O_TAKE && !md[0]) next = S_TAKE;          // it was taken: sleep
            end
            S_TAKE: begin
                addr_sel = A_EA;                                    // the address to watch
                if (wake)              next = S_ACC;                // written: try again
                else if (!int_request) next = S_TAKE;
            end

            default: next = S_JAM;                                  // S_JAM: stop
        endcase

        // ---------------- EXECUTE ----------------
        // operand = data_in (read), md (read-modify-write), a register (implied)
        if (exec_read)
            case (op)
                O_LDA: begin load_a = 1'b1; p_mask = NZ; end
                O_LDX: begin load_x = 1'b1; p_mask = NZ; end
                O_LDY: begin load_y = 1'b1; p_mask = NZ; end
                O_ADC: begin alu_op = OP_ADC; alu_dec = 1'b1; din_sel = D_ALU; load_a = 1'b1;
                             p_sel = P_ALU; p_mask = NVZC; end
                O_SBC: begin alu_op = OP_SBC; alu_dec = 1'b1; din_sel = D_ALU; load_a = 1'b1;
                             p_sel = P_ALU; p_mask = NVZC; end
                O_AND: begin alu_op = OP_AND; din_sel = D_ALU; load_a = 1'b1; p_sel = P_ALU; p_mask = NZ; end
                O_ORA: begin alu_op = OP_ORA; din_sel = D_ALU; load_a = 1'b1; p_sel = P_ALU; p_mask = NZ; end
                O_EOR: begin alu_op = OP_EOR; din_sel = D_ALU; load_a = 1'b1; p_sel = P_ALU; p_mask = NZ; end
                O_CMP: begin alu_op = OP_CMP; p_sel = P_ALU; p_mask = NZC; end
                O_CPX: begin alu_op = OP_CMP; alu_a_sel = R_X; p_sel = P_ALU; p_mask = NZC; end
                O_CPY: begin alu_op = OP_CMP; alu_a_sel = R_Y; p_sel = P_ALU; p_mask = NZC; end
                O_BIT: begin alu_op = OP_AND; p_sel = P_BIT; p_mask = NVZ; end
                default: ;
            endcase

        if (exec_store) begin
            we = 1'b1;
            dout_sel = (op == O_STX) ? DO_X : (op == O_STY) ? DO_Y : DO_A;
        end

        if (exec_rmw) begin
            we = 1'b1;  dout_sel = DO_ALU;  alu_a_sel = R_MD;  p_sel = P_ALU;  p_mask = NZC;
            case (op)
                O_ASL: alu_op = OP_ASL;
                O_LSR, O_TAKE: alu_op = OP_LSR;
                O_ROL: alu_op = OP_ROL;
                O_ROR: alu_op = OP_ROR;
                O_INC: begin alu_op = OP_ADC; alu_b_one = 1'b1; alu_c_sel = C_0; p_mask = NZ; end
                default: begin alu_op = OP_SBC; alu_b_one = 1'b1; alu_c_sel = C_1; p_mask = NZ; end  // DEC
            endcase
        end

        if (exec_imp)
            case (op)
                O_ASL: begin alu_op = OP_ASL; din_sel = D_ALU; load_a = 1'b1; p_sel = P_ALU; p_mask = NZC; end
                O_LSR: begin alu_op = OP_LSR; din_sel = D_ALU; load_a = 1'b1; p_sel = P_ALU; p_mask = NZC; end
                O_ROL: begin alu_op = OP_ROL; din_sel = D_ALU; load_a = 1'b1; p_sel = P_ALU; p_mask = NZC; end
                O_ROR: begin alu_op = OP_ROR; din_sel = D_ALU; load_a = 1'b1; p_sel = P_ALU; p_mask = NZC; end
                O_INX: begin alu_a_sel = R_X; alu_b_one = 1'b1; alu_c_sel = C_0; din_sel = D_ALU; load_x = 1'b1; p_mask = NZ; end
                O_INY: begin alu_a_sel = R_Y; alu_b_one = 1'b1; alu_c_sel = C_0; din_sel = D_ALU; load_y = 1'b1; p_mask = NZ; end
                O_DEX: begin alu_op = OP_SBC; alu_a_sel = R_X; alu_b_one = 1'b1; alu_c_sel = C_1;
                             din_sel = D_ALU; load_x = 1'b1; p_mask = NZ; end
                O_DEY: begin alu_op = OP_SBC; alu_a_sel = R_Y; alu_b_one = 1'b1; alu_c_sel = C_1;
                             din_sel = D_ALU; load_y = 1'b1; p_mask = NZ; end
                O_TAX: begin din_sel = D_A;  load_x = 1'b1; p_mask = NZ; end
                O_TAY: begin din_sel = D_A;  load_y = 1'b1; p_mask = NZ; end
                O_TXA: begin din_sel = D_X;  load_a = 1'b1; p_mask = NZ; end
                O_CID: begin din_sel = D_ID; load_a = 1'b1; p_mask = NZ; end
                O_TYA: begin din_sel = D_Y;  load_a = 1'b1; p_mask = NZ; end
                O_TSX: begin din_sel = D_SP; load_x = 1'b1; p_mask = NZ; end
                O_TXS: begin din_sel = D_X;  load_sp = 1'b1; end    // no flags
                O_CLC: begin p_sel = P_ZERO; p_mask = F_C; end
                O_SEC: begin p_sel = P_ONES; p_mask = F_C; end
                O_CLI: begin p_sel = P_ZERO; p_mask = F_I; end
                O_SEI: begin p_sel = P_ONES; p_mask = F_I; end
                O_CLV: begin p_sel = P_ZERO; p_mask = F_V; end
                O_CLD: begin p_sel = P_ZERO; p_mask = F_D; end
                O_SED: begin p_sel = P_ONES; p_mask = F_D; end
                default: ;                                          // NOP
            endcase

        // ---------------- RDY ----------------
        // Not ready: keep the bus request (addr, data_out, we) and change nothing.
        if (!rdy) begin
            pc_inc = 1'b0;  pc_load = 1'b0;  pc_branch = 1'b0;
            load_a = 1'b0;  load_x = 1'b0;  load_y = 1'b0;  load_sp = 1'b0;
            sp_inc = 1'b0;  sp_dec = 1'b0;  p_mask = 8'd0;
            ir_load = 1'b0;  ir_brk = 1'b0;  adl_load = 1'b0;  adl_index = 1'b0;
            adh_load = 1'b0;  adh_zero = 1'b0;  adh_fix = 1'b0;  ptr_load = 1'b0;  ptr_index = 1'b0;
            md_load = 1'b0;  int_check = 1'b0;  vec_set = 1'b0;
            next = state;
        end
    end

    // =========================================================================
    // Control unit registers: state, IR, address latches, interrupts
    // =========================================================================
    always @(posedge clk) begin
        state <= rst ? S_RST0 : next;

        if (ir_brk)        ir <= 8'h00;                   // interrupt: force BRK
        else if (ir_load)  ir <= data_in;

        if (adl_load)        adl <= data_in;
        else if (adl_index)  begin adl <= adl_sum[7:0]; page_cross <= adl_sum[8]; end

        if (adh_load)        adh <= data_in;
        else if (adh_zero)   adh <= 8'h00;
        else if (adh_fix)    adh <= adh + {7'd0, page_cross};

        if (ptr_load)        ptr <= data_in;
        else if (ptr_index)  ptr <= ptr + x;

        if (md_load)         md <= data_in;

        if (int_check)
            int_kind <= !int_request ? K_NONE : nmi_pending ? K_NMI : K_IRQ;

        nmi_prev <= nmi;
        if (rst)                                   nmi_pending <= 1'b0;
        else if (nmi && !nmi_prev)                 nmi_pending <= 1'b1;   // rising edge
        else if (int_check && nmi_pending)         nmi_pending <= 1'b0;   // taken now

        if (rst)          vec <= 16'hFFFC;
        else if (vec_set) vec <= (int_kind == K_NMI) ? 16'hFFFA : 16'hFFFE;
    end
endmodule

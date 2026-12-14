`default_nettype none
`timescale 1ns/1ps

// A tiny 6502: the ALU (09), the registers (10) and the PC (11), wired together
// and driven by a CONTROL UNIT - the state machine below, which does in
// hardware what the testbenches of 10 and 11 did by hand.
//
// Every clock the control unit looks at two things - the STATE (which clock of
// the instruction this is) and IR (the opcode being executed) - and sets the
// control signals: what goes on the address bus, which register loads, which
// flags change, what the PC does.
//
//   RST0, RST1  read the reset vector at $FFFC/$FFFD into the PC
//   FETCH       read the opcode at PC into IR, PC+1        (SYNC = 1, as on the chip)
//   T1          second clock: operand byte, or execute a 1-byte instruction
//   T2, T3      third and fourth clocks of longer instructions
//   JAM         unknown opcode: stop (the real chip's KIL opcodes do the same)
//
// The bus is the 6502's: a 16-bit address out, 8-bit data in and out, and a
// write strobe. Memory answers within the same clock (like the async SRAM and
// ROM of a real 6502 computer). Clock counts match a real 6502 for every
// instruction here, except the reset sequence (2 clocks, not 7) and a taken
// branch to another page (no extra clock).
//
// Instructions: LDA LDX LDY ADC SBC CMP (immediate), LDA STA (absolute),
// INX DEX INY DEY TAX TXA TAY TYA CLC SEC NOP, BNE BEQ, JMP.
module cpu6502 (
    input  wire        clk,
    input  wire        rst,
    output reg  [15:0] addr,
    input  wire [7:0]  data_in,
    output reg  [7:0]  data_out,
    output reg         we,          // write data_out to addr on this clock
    output reg         sync         // this clock fetches an opcode
);
    // Opcodes
    localparam [7:0] LDA_IMM = 8'hA9, LDX_IMM = 8'hA2, LDY_IMM = 8'hA0,
                     ADC_IMM = 8'h69, SBC_IMM = 8'hE9, CMP_IMM = 8'hC9,
                     LDA_ABS = 8'hAD, STA_ABS = 8'h8D, JMP_ABS = 8'h4C,
                     INX = 8'hE8, DEX = 8'hCA, INY = 8'hC8, DEY = 8'h88,
                     TAX = 8'hAA, TXA = 8'h8A, TAY = 8'hA8, TYA = 8'h98,
                     CLC = 8'h18, SEC = 8'h38, NOP = 8'hEA,
                     BNE = 8'hD0, BEQ = 8'hF0;
    // ALU operations (as in alu6502.v)
    localparam [3:0] OP_ADC = 4'd0, OP_SBC = 4'd1, OP_CMP = 4'd2;
    // Flag masks, bit layout of P: N V - B D I Z C
    localparam [7:0] F_N = 8'h80, F_V = 8'h40, F_Z = 8'h02, F_C = 8'h01,
                     NZ = F_N | F_Z, NZC = NZ | F_C, NVZC = NZC | F_V;
    // States
    localparam [2:0] S_RST0 = 3'd0, S_RST1 = 3'd1, S_FETCH = 3'd2,
                     S_T1 = 3'd3, S_T2 = 3'd4, S_T3 = 3'd5, S_JAM = 3'd6;

    reg [2:0] state, next;
    reg [7:0] ir;                   // instruction register: the opcode
    reg [7:0] adl, adh;             // operand latches: address low/high, branch offset

    // --- control signals: set by the control unit below ---
    // Selects say WHERE data comes from; the datapath muxes do the moving.
    localparam [1:0] A_PC = 2'd0, A_VEC_LO = 2'd1, A_VEC_HI = 2'd2, A_OPER = 2'd3;  // address bus
    localparam [2:0] D_DATA = 3'd0, D_ALU = 3'd1, D_A = 3'd2, D_X = 3'd3, D_Y = 3'd4; // din
    localparam [1:0] P_NZ = 2'd0, P_ALU = 2'd1, P_ZERO = 2'd2, P_ONES = 2'd3;       // p_in
    localparam [1:0] R_A = 2'd0, R_X = 2'd1, R_Y = 2'd2;                            // ALU input a
    localparam [1:0] C_FLAG = 2'd0, C_0 = 2'd1, C_1 = 2'd2;                         // ALU carry in

    reg  [1:0] addr_sel, p_sel, alu_a_sel, alu_c_sel;
    reg  [2:0] din_sel;
    reg        alu_b_one;                       // ALU input b: 1, or the data bus
    reg  [3:0] alu_op;
    reg        pc_inc, pc_load, pc_branch;
    reg        load_a, load_x, load_y;
    reg  [7:0] p_mask;

    // --- datapath: the parts from lessons 09-11, and the muxes between them ---
    wire [15:0] pc;
    wire [7:0]  a, x, y, sp, p;
    wire [7:0]  alu_result;
    wire        alu_n, alu_v, alu_z, alu_c_out;
    wire [7:0]  alu_flags = {alu_n, alu_v, 4'b0000, alu_z, alu_c_out};

    function [7:0] nz(input [7:0] val);              // N and Z of a value
        nz = {val[7], 5'b00000, (val == 8'd0), 1'b0};
    endfunction

    wire [7:0] din   = (din_sel == D_ALU) ? alu_result :
                       (din_sel == D_A)   ? a :
                       (din_sel == D_X)   ? x :
                       (din_sel == D_Y)   ? y : data_in;
    wire [7:0] p_in  = (p_sel == P_ALU)  ? alu_flags :
                       (p_sel == P_ZERO) ? 8'h00 :
                       (p_sel == P_ONES) ? 8'hFF : nz(din);
    wire [7:0] alu_a = (alu_a_sel == R_X) ? x : (alu_a_sel == R_Y) ? y : a;
    wire [7:0] alu_b = alu_b_one ? 8'd1 : data_in;
    wire       alu_c = (alu_c_sel == C_0) ? 1'b0 : (alu_c_sel == C_1) ? 1'b1 : p[0];

    always @(*)
        case (addr_sel)
            A_VEC_LO: addr = 16'hFFFC;
            A_VEC_HI: addr = 16'hFFFD;
            A_OPER:   addr = {adh, adl};
            default:  addr = pc;
        endcase

    always @(*) data_out = a;                        // only STA writes

    pc6502   u_pc   (.clk(clk), .inc(pc_inc), .load(pc_load), .load_value({data_in, adl}),
                     .branch(pc_branch), .offset(adl), .pc(pc));
    regs6502 u_regs (.clk(clk), .rst(rst), .din(din), .load_a(load_a), .load_x(load_x),
                     .load_y(load_y), .load_sp(1'b0), .sp_inc(1'b0), .sp_dec(1'b0),
                     .p_mask(p_mask), .p_in(p_in), .a(a), .x(x), .y(y), .sp(sp), .p(p));
    alu6502  u_alu  (.op(alu_op), .a(alu_a), .b(alu_b), .c_in(alu_c), .v_in(p[6]),
                     .result(alu_result), .n_out(alu_n), .v_out(alu_v), .z_out(alu_z),
                     .c_out(alu_c_out));

    wire taken = (ir == BNE) ? ~p[1] : p[1];        // BNE: Z=0, BEQ: Z=1

    // --- control unit: combinational decode of (state, ir) ---
    // It reads only registers (state, ir, p), never the datapath's combinational
    // outputs: otherwise control -> ALU -> control would form a loop.
    always @(*) begin
        // Defaults: read at PC, nothing loads, nothing changes, next = FETCH.
        addr_sel = A_PC;  we = 1'b0;  sync = 1'b0;
        pc_inc = 1'b0;  pc_load = 1'b0;  pc_branch = 1'b0;
        load_a = 1'b0;  load_x = 1'b0;  load_y = 1'b0;
        din_sel = D_DATA;  p_sel = P_NZ;  p_mask = 8'd0;
        alu_op = OP_ADC;  alu_a_sel = R_A;  alu_b_one = 1'b0;  alu_c_sel = C_FLAG;
        next = S_FETCH;

        case (state)
            S_RST0:  begin addr_sel = A_VEC_LO; next = S_RST1; end   // low byte -> adl
            S_RST1:  begin addr_sel = A_VEC_HI; pc_load = 1'b1; end  // PC = {high, adl}
            S_FETCH: begin sync = 1'b1; pc_inc = 1'b1; next = S_T1; end

            S_T1: case (ir)
                // immediate: the operand is the byte at PC; loads set N Z from it
                LDA_IMM: begin pc_inc = 1'b1; load_a = 1'b1; p_mask = NZ; end
                LDX_IMM: begin pc_inc = 1'b1; load_x = 1'b1; p_mask = NZ; end
                LDY_IMM: begin pc_inc = 1'b1; load_y = 1'b1; p_mask = NZ; end
                ADC_IMM: begin pc_inc = 1'b1; din_sel = D_ALU; load_a = 1'b1;
                               p_sel = P_ALU; p_mask = NVZC; end
                SBC_IMM: begin pc_inc = 1'b1; alu_op = OP_SBC; din_sel = D_ALU; load_a = 1'b1;
                               p_sel = P_ALU; p_mask = NVZC; end
                CMP_IMM: begin pc_inc = 1'b1; alu_op = OP_CMP; p_sel = P_ALU; p_mask = NZC; end
                // increments and decrements on the ALU's adder: x+1 = ADC 1, x-1 = SBC 1
                INX: begin alu_a_sel = R_X; alu_b_one = 1'b1; alu_c_sel = C_0;
                           din_sel = D_ALU; load_x = 1'b1; p_mask = NZ; end
                DEX: begin alu_op = OP_SBC; alu_a_sel = R_X; alu_b_one = 1'b1; alu_c_sel = C_1;
                           din_sel = D_ALU; load_x = 1'b1; p_mask = NZ; end
                INY: begin alu_a_sel = R_Y; alu_b_one = 1'b1; alu_c_sel = C_0;
                           din_sel = D_ALU; load_y = 1'b1; p_mask = NZ; end
                DEY: begin alu_op = OP_SBC; alu_a_sel = R_Y; alu_b_one = 1'b1; alu_c_sel = C_1;
                           din_sel = D_ALU; load_y = 1'b1; p_mask = NZ; end
                // transfers: one register onto din, another loads it
                TAX: begin din_sel = D_A; load_x = 1'b1; p_mask = NZ; end
                TXA: begin din_sel = D_X; load_a = 1'b1; p_mask = NZ; end
                TAY: begin din_sel = D_A; load_y = 1'b1; p_mask = NZ; end
                TYA: begin din_sel = D_Y; load_a = 1'b1; p_mask = NZ; end
                CLC: begin p_sel = P_ZERO; p_mask = F_C; end
                SEC: begin p_sel = P_ONES; p_mask = F_C; end
                NOP: ;
                // branch: read the offset (-> adl); a third clock only if taken
                BNE, BEQ: begin pc_inc = 1'b1; if (taken) next = S_T2; end
                // absolute: read the address low byte (-> adl)
                JMP_ABS, LDA_ABS, STA_ABS: begin pc_inc = 1'b1; next = S_T2; end
                default: next = S_JAM;
            endcase

            S_T2: case (ir)
                BNE, BEQ: pc_branch = 1'b1;                       // PC + offset in adl
                JMP_ABS:  pc_load = 1'b1;                         // PC = {high byte, adl}
                LDA_ABS, STA_ABS: begin pc_inc = 1'b1; next = S_T3; end   // high byte -> adh
                default:  next = S_JAM;
            endcase

            S_T3: begin
                addr_sel = A_OPER;                                // the operand's address
                case (ir)
                    STA_ABS: we = 1'b1;
                    LDA_ABS: begin load_a = 1'b1; p_mask = NZ; end
                    default: next = S_JAM;
                endcase
            end

            default: next = S_JAM;                                // S_JAM: stay forever
        endcase
    end

    // --- control unit: state and latches ---
    always @(posedge clk) begin
        state <= rst ? S_RST0 : next;
        if (state == S_FETCH)                   ir  <= data_in;
        if (state == S_RST0 || state == S_T1)   adl <= data_in;
        if (state == S_T2)                      adh <= data_in;
    end

    // Not used by these instructions.
    wire unused = &{1'b0, sp, p[7], p[5:2]};
endmodule

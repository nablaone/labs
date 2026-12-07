/*
 * pipeline7.v
 * Let us see how to morph our multi-cycle CPU into a pipelined CPU !
 * Step 7: a flavor of branch prediction
 *  static branch prediction
 *     Backward branch: predict branch
 *     Forward  branch: predict no branch
 *
 * TODO: double check, triple check with always predict, never predict
 *    and forward/backward.
 */

/*
 * labs/riscv experiment 06: pipeline7.v from Bruno Levy's "From Blinker
 * to RISC-V, episode II" (learn-fpga commit f5ada24), adapted to the
 * lab bench with no ISA change (RV32I + rdcycle).
 *
 *   F -> D -> E -> M -> W     5 stages, register forwarding E<-M, E<-W,
 *                             1-cycle load-use stall, static branch
 *                             prediction (backward taken, forward not)
 *
 * Changes, all marked [exp06]:
 *  - internal PROGROM/DATARAM replaced by two ports onto the bench's
 *    shared RAM (common/sim/soc_h.v): an I port read in F (the bench's
 *    registered i_rdata *is* FD_instr) and a D port in M (load data comes
 *    back registered, in W). This is the same timing as the original BRAMs.
 *  - its IO page (address bit 22) and the SOC module are removed. The
 *    UART and exit device live in the bench, at the lab's memory map.
 *  - RESET_ADDR parameter (PC used to reset to 0).
 *  - pipeline registers DE/EM/MW_instr reset to NOP, EM_JumpOrBranchNow
 *    to 0, and the register file initialised under BENCH. The tutorial
 *    ran under Verilator, which zero-initialises everything; under Icarus
 *    the X values never clear.
 *  - riscv_disassembly.v is only included with VERBOSE.
 *  - MW_CSRresult assigned with '<=' (was '=' in a clocked block, a
 *    simulation race with the register-file write).
 */

/*
 * labs/riscv experiment 07: 06 + Zmmul + the lab's custom mac.
 * Changes marked [exp07].
 *
 *  - Zmmul (mul, mulh, mulhsu, mulhu): one 33x33 signed multiplier in E,
 *    combinational, so no stall (same design as experiment 03).
 *    div/rem (not in Zmmul) write 0.
 *  - mac rd, rs1, rs2 (custom-0, funct3=000): rd = rd + rs1*rs2. Its
 *    third operand, the old rd, is a third register-file read in E, and
 *    it gets the same forwarding as rs1/rs2 (from M and from W), so a
 *    chain of macs into one accumulator runs back to back without
 *    stalls. It also joins the load-use hazard check (lb a0; mac a0,...
 *    stalls one cycle, like any consumer of a load).
 *  - writesRd: custom-0 ops other than mac don't write rd (upstream's
 *    writesRd is "anything but store/branch", so an unknown opcode
 *    would write garbage).
 */

/*
 * labs/riscv experiment 08: 07 + the RVV vector unit (vu.v from
 * experiment 05: VLEN=128, element-serial). Changes marked [exp08].
 *
 *   ... F   D   E=vector  [ M=bubble  W=bubble ] ...
 *                 │ start (instr, forwarded x[rs1])
 *                 ▼
 *          vector unit ── owns the D port while not idle
 *                 │ done (+ scalar result for vsetvli / vmv.x.s)
 *                 ▼
 *   the instruction moves on to M and W like any ALU op
 *
 *  - a vector instruction (OP-V, LOAD-FP, STORE-FP) in E starts the
 *    vector unit and freezes F, D and E until 'done'. M and W get bubbles
 *    meanwhile, so older instructions drain. The unit's first bus cycle
 *    comes two cycles after start, by which time M holds a bubble, so it
 *    can have the D port to itself.
 *  - on done the instruction goes to M with E_result = the unit's scalar
 *    result. If the unit has no scalar result, rd is zeroed in EM_instr,
 *    so the normal write-back and forwarding logic leave the register
 *    file alone. (Otherwise writesRd would write vector stores' vs3
 *    field as rd.)
 *  - new output 'illegal' (unsupported vector instruction).
 */

/*
 * labs/riscv experiment 10: 09 + two inference opcodes, chosen from the
 * exp 09 profile (docs/profile-exp09.md). Changes marked [exp10].
 * Semantics and C reference: common/sw/rt/xops.h.
 *
 *  - dot4 rd, rs1, rs2 (custom-0, funct3=001): rd += sum of 4 x s8*s8.
 *    Four 8x8 signed multipliers and an adder tree in E. It reads rd as
 *    the accumulator through mac's third read port and forwarding.
 *  - mulsr rd, rs1, rs2, rs3 (custom-1, R4, funct3=000, funct2=00):
 *    rd = low 32 bits of round((int64) rs1*rs2 >> rs3), rs3 a signed
 *    shift (<= 0 shifts left). It reuses the Zmmul 33x33 multiplier in
 *    signed x signed mode, then a 64-bit rounding barrel shifter, all in
 *    E (a long combinational path: a candidate for pipelining once fmax
 *    matters).
 *  - the third read port is now "operand 3": rs3 (bits 31:27) for
 *    mulsr, rd for mac/dot4. Forwarding and the load-use check compare
 *    against that index (r3Id).
 */

/*
 * labs/riscv experiment 13: 10 + int4 dot products. Changes marked
 * [exp13]. Semantics and C reference: common/sw/rt/xops4.h.
 *
 *  - dot4w4l rd, rs1, rs2 (custom-0, funct3=010) and dot4w4h (011):
 *    rd += sum_k s8(rs1.byte[k]) * s4(rs2.nibble[k])     k = 0..3 (l)
 *                                  s4(rs2.nibble[k+4])            (h)
 *    int8 activations x int4 weights ("W4A8"). A weight word holds 8
 *    nibbles; the pair l/h consumes it against two activation words.
 *    Hardware: none new. The nibbles are sign-extended to bytes and
 *    muxed in front of dot4's four 8x8 multipliers.
 *    Why two instructions: 8 weights need 8 activation bytes (two
 *    registers) plus the weight word plus the accumulator = 4 register
 *    reads, and the register file has 3 read ports.
 *  - dot8w4a4 rd, rs1, rs2 (custom-0, funct3=100):
 *    rd += sum_{k=0..7} s4(rs1.nibble[k]) * s4(rs2.nibble[k])
 *    int4 x int4 ("W4A4"): 8 MACs per instruction. Eight new 4x4
 *    signed multipliers (8-bit products) and an 8-input adder tree.
 *  - all three read rd as the accumulator, like dot4: same third read
 *    port, forwarding and load-use check, and they write rd.
 */

`default_nettype none

//`define VERBOSE

/******************************************************************************/

module Processor #(
    parameter RESET_ADDR = 32'h00000000          // [exp06]
) (
    input 	  clk,
    input 	  resetn,
    // [exp06] instruction port (read in F, data registered by the RAM)
    output [31:0] i_addr,
    output        i_rstrb,
    input  [31:0] i_rdata,
    // [exp06] data port (access in M, load data registered by the RAM)
    output [31:0] d_addr,
    output [31:0] d_wdata,
    output [3:0]  d_wmask,
    output        d_rstrb,
    input  [31:0] d_rdata,

    output        illegal                        // [exp08]
);

`ifdef VERBOSE
`include "riscv_disassembly.v"
`endif

/******************************************************************************/

 /*
   Reminder for the 10 RISC-V codeops
   ----------------------------------
   ALUreg  // rd <- rs1 OP rs2
   ALUimm  // rd <- rs1 OP Iimm
   Branch  // if(rs1 OP rs2) PC<-PC+Bimm
   JALR    // rd <- PC+4; PC<-rs1+Iimm
   JAL     // rd <- PC+4; PC<-PC+Jimm
   AUIPC   // rd <- PC + Uimm
   LUI     // rd <- Uimm
   Load    // rd <- mem[rs1+Iimm]
   Store   // mem[rs1+Simm] <- rs2
   SYSTEM  // special
 */

/******************************************************************************/

   /* Instruction decoder as functions (we will use them several times) */

   /* The 10 "recognizers" for the 10 codeops */
   function isALUreg; input [31:0] I; isALUreg=(I[6:0]==7'b0110011); endfunction
   function isALUimm; input [31:0] I; isALUimm=(I[6:0]==7'b0010011); endfunction
   function isBranch; input [31:0] I; isBranch=(I[6:0]==7'b1100011); endfunction
   function isJALR;   input [31:0] I; isJALR  =(I[6:0]==7'b1100111); endfunction
   function isJAL;    input [31:0] I; isJAL   =(I[6:0]==7'b1101111); endfunction
   function isAUIPC;  input [31:0] I; isAUIPC =(I[6:0]==7'b0010111); endfunction
   function isLUI;    input [31:0] I; isLUI   =(I[6:0]==7'b0110111); endfunction
   function isLoad;   input [31:0] I; isLoad  =(I[6:0]==7'b0000011); endfunction
   function isStore;  input [31:0] I; isStore =(I[6:0]==7'b0100011); endfunction
   function isSYSTEM; input [31:0] I; isSYSTEM=(I[6:0]==7'b1110011); endfunction

   // [exp07] M extension (funct7=0000001) and the custom-0 mac
   function isMULDIV; input [31:0] I; isMULDIV=isALUreg(I) && I[25];  endfunction
   function isCUSTOM0;input [31:0] I; isCUSTOM0=(I[6:0]==7'b0001011); endfunction
   function isMAC;    input [31:0] I; isMAC=isCUSTOM0(I) && I[14:12]==3'b000; endfunction

   // [exp10] inference opcodes
   function isDOT4;   input [31:0] I; isDOT4=isCUSTOM0(I) && I[14:12]==3'b001; endfunction
   // [exp13] int4 dot products
   function isDOT4W4L;input [31:0] I; isDOT4W4L=isCUSTOM0(I) && I[14:12]==3'b010; endfunction
   function isDOT4W4H;input [31:0] I; isDOT4W4H=isCUSTOM0(I) && I[14:12]==3'b011; endfunction
   function isDOT8W4A4;input [31:0] I; isDOT8W4A4=isCUSTOM0(I) && I[14:12]==3'b100; endfunction
   // every dot product: reads rs1, rs2 and rd (accumulator), writes rd
   function isDOTX;   input [31:0] I;
      isDOTX = isDOT4(I) || isDOT4W4L(I) || isDOT4W4H(I) || isDOT8W4A4(I);
   endfunction
   function isCUSTOM1;input [31:0] I; isCUSTOM1=(I[6:0]==7'b0101011); endfunction
   function isMULSR;  input [31:0] I; isMULSR=isCUSTOM1(I) && I[14:12]==3'b000 && I[26:25]==2'b00; endfunction

   // [exp08] vector instructions: OP-V, and LOAD-FP/STORE-FP (vector
   // loads/stores; there is no scalar FP)
   function isVEC;    input [31:0] I; isVEC=(I[6:0]==7'b1010111) ||
                                            (I[6:0]==7'b0000111) ||
                                            (I[6:0]==7'b0100111); endfunction

   /* Register indices */
   function [4:0] rs1Id; input [31:0] I; rs1Id = I[19:15];      endfunction
   function [4:0] rs2Id; input [31:0] I; rs2Id = I[24:20];      endfunction
   function [4:0] shamt; input [31:0] I; shamt = I[24:20];      endfunction
   function [4:0] rdId;  input [31:0] I; rdId  = I[11:7];       endfunction
   // [exp10] the third source operand: rs3 for mulsr (R4), rd for mac/dot4
   function [4:0] r3Id;  input [31:0] I; r3Id  = isMULSR(I) ? I[31:27] : I[11:7]; endfunction
   function [1:0] csrId; input [31:0] I; csrId = {I[27],I[21]}; endfunction

   /* funct3 and funct7 */
   function [2:0] funct3; input [31:0] I; funct3 = I[14:12]; endfunction
   function [6:0] funct7; input [31:0] I; funct7 = I[31:25]; endfunction


   /* EBREAK and CSRRS instruction "recognizers" */
   function isEBREAK;
      input [31:0] I;
      isEBREAK = (isSYSTEM(I) && funct3(I) == 3'b000);
   endfunction

   function isCSRRS;
      input [31:0] I;
      isCSRRS = (isSYSTEM(I) && funct3(I) == 3'b010);
   endfunction

   /* The 5 immediate formats */
   function [31:0] Uimm;
      input [31:0] I;
      Uimm={I[31:12],{12{1'b0}}};
   endfunction

   function [31:0] Iimm;
      input [31:0] I;
      Iimm={{21{I[31]}},I[30:20]};
   endfunction

   function [31:0] Simm;
      input [31:0] I;
      Simm={{21{I[31]}},I[30:25],I[11:7]};
   endfunction

   function [31:0] Bimm;
      input [31:0] I;
      Bimm = {{20{I[31]}},I[7],I[30:25],I[11:8],1'b0};
   endfunction

   function [31:0] Jimm;
      input [31:0] I;
      Jimm = {{12{I[31]}},I[19:12],I[20],I[30:21],1'b0};
   endfunction

   function writesRd;
      input [31:0] I;
      writesRd = !isStore(I) && !isBranch(I) &&
                 !(isCUSTOM0(I) && !isMAC(I) && !isDOTX(I)) &&  // [exp07][exp10][exp13]
                 !(isCUSTOM1(I) && !isMULSR(I));                 // [exp10]
   endfunction

   function readsRs1;
      input [31:0] I;
      readsRs1 = !(isJAL(I) || isAUIPC(I) || isLUI(I));
   endfunction

   function readsRs2;
      input [31:0] I;
      readsRs2 = isALUreg(I) || isBranch(I) || isStore(I) || isMAC(I) || // [exp07]
                 isDOTX(I) || isMULSR(I);                                  // [exp10][exp13]
   endfunction

   // [exp07] mac reads rd as its accumulator
   // [exp10] ... and so does dot4; mulsr reads rs3 (all via r3Id)
   function readsRd;
      input [31:0] I;
      readsRd = isMAC(I) || isDOTX(I) || isMULSR(I);                    // [exp13] isDOTX
   endfunction

/******************************************************************************/

   reg [63:0] cycle;
   reg [63:0] instret;

   always @(posedge clk) begin
      cycle <= !resetn ? 0 : cycle + 1;
   end

   wire D_flush;
   wire E_flush;

   wire F_stall;
   wire D_stall;

   wire halt; // Halt execution (on ebreak)

/******************************************************************************/

   localparam NOP = 32'b0000000_00000_00000_000_00000_0110011;

                      /***  F: Instruction fetch ***/

   reg  [31:0] 	  PC;

   // [exp06] PROGROM is now the bench's RAM, through the I port
   assign i_addr  = F_PC;
   assign i_rstrb = !F_stall;

   // Note: E's jumpOrBranch signals are registered in EM (1 cycle later),
   // hence taken into account in F_PC mux (1 cycle before). Doing so
   // avoids a *huge* critical path (that generates E_JumpOrBranch, that
   // uses the ALU branch result E_takeBranch, and hence that comprises
   // register forwarding  & ALU)

   wire [31:0] F_PC =
	       D_JumpOrBranchNow  ? D_JumpOrBranchAddr  :
	       EM_JumpOrBranchNow ? EM_JumpOrBranchAddr :
	                            PC;

   always @(posedge clk) begin

      if(!F_stall) begin
	 // [exp06] FD_instr <= PROGROM[F_PC[15:2]] now happens in the RAM
	 FD_PC    <= F_PC;
	 PC       <= F_PC+4;
      end


      // Cannot write NOP to FD_instr, because
      // whenever a BRAM read is involved, do
      // nothing else than sending the result
      // to a reg.
      FD_nop <= D_flush | !resetn;

      if(!resetn) begin
	 PC <= RESET_ADDR;                       // [exp06] was 0
      end
   end

/******************************************************************************/
   reg [31:0] FD_PC;
   wire [31:0] FD_instr = i_rdata;              // [exp06] the RAM's output register
   reg 	      FD_nop;
/******************************************************************************/

                     /*** D: Instruction decode ***/

   // BTFNT (Backwards taken forwards not taken)

   wire       D_predictBranch = FD_instr[31];

   // Next fetch gets address from JAL target or from Branch target
   // if branch is predicted.

   wire        D_JumpOrBranchNow = !FD_nop && (
                   isJAL(FD_instr) ||
                  (isBranch(FD_instr) && D_predictBranch)
               );

   wire [31:0] D_JumpOrBranchAddr =
               FD_PC + (isJAL(FD_instr) ? Jimm(FD_instr) : Bimm(FD_instr));

   /** These three signals come from the Writeback stage **/
   wire        wbEnable;
   wire [31:0] wbData;
   wire [4:0]  wbRdId;

   reg [31:0] RegisterBank [0:31];
`ifdef BENCH
   integer i;                                    // [exp06] x0 must read 0
   initial for (i = 0; i < 32; i = i + 1) RegisterBank[i] = 0;
`endif
   always @(posedge clk) begin

      if(!D_stall) begin
	 DE_PC    <= FD_PC;
	 DE_instr <= (E_flush | FD_nop) ? NOP : FD_instr;
	 DE_predictBranch <= D_predictBranch;
      end

      if(E_flush | !resetn) begin                // [exp06] + reset
	 DE_instr <= NOP;
      end

      if(wbEnable) begin
	 RegisterBank[wbRdId] <= wbData;
      end
   end

/******************************************************************************/
   reg [31:0] DE_PC;
   reg [31:0] DE_instr;
   wire [31:0] DE_rs1 = RegisterBank[rs1Id(DE_instr)];
   wire [31:0] DE_rs2 = RegisterBank[rs2Id(DE_instr)];
   wire [31:0] DE_rd  = RegisterBank[r3Id(DE_instr)];   // [exp07] third read, [exp10] r3Id
   reg 	       DE_predictBranch;
/******************************************************************************/

                     /*** E: Execute ***/

   /*********** Registrer forwarding ************************************/

   wire E_M_fwd_rs1 = rdId(EM_instr) != 0 && writesRd(EM_instr) &&
	              (rdId(EM_instr) == rs1Id(DE_instr));

   wire E_W_fwd_rs1 = rdId(MW_instr) != 0 && writesRd(MW_instr) &&
	              (rdId(MW_instr) == rs1Id(DE_instr));

   wire E_M_fwd_rs2 = rdId(EM_instr) != 0 && writesRd(EM_instr) &&
	              (rdId(EM_instr) == rs2Id(DE_instr));

   wire E_W_fwd_rs2 = rdId(MW_instr) != 0 && writesRd(MW_instr) &&
	              (rdId(MW_instr) == rs2Id(DE_instr));

   wire [31:0] E_rs1 = E_M_fwd_rs1 ? EM_Eresult :
	               E_W_fwd_rs1 ? wbData     :
	               DE_rs1;

   wire [31:0] E_rs2 = E_M_fwd_rs2 ? EM_Eresult :
	               E_W_fwd_rs2 ? wbData     :
	               DE_rs2;

   // [exp07] forwarding for the third operand (mac's accumulator)
   // [exp10] compared against the third operand's index, r3Id
   wire E_M_fwd_rd = rdId(EM_instr) != 0 && writesRd(EM_instr) &&
	             (rdId(EM_instr) == r3Id(DE_instr));

   wire E_W_fwd_rd = rdId(MW_instr) != 0 && writesRd(MW_instr) &&
	             (rdId(MW_instr) == r3Id(DE_instr));

   wire [31:0] E_rdv = E_M_fwd_rd ? EM_Eresult :
	               E_W_fwd_rd ? wbData     :
	               DE_rd;

   /*********** the ALU *************************************************/

   wire [31:0] E_aluIn1 = E_rs1;

   wire [31:0] E_aluIn2 =
         (isALUreg(DE_instr) | isBranch(DE_instr)) ? E_rs2 : Iimm(DE_instr);

   wire [4:0]  E_shamt  = isALUreg(DE_instr) ? E_rs2[4:0] : shamt(DE_instr);

   wire E_minus = DE_instr[30] & isALUreg(DE_instr);
   wire E_arith_shift = DE_instr[30];

   // The adder is used by both arithmetic instructions and JALR.
   wire [31:0] E_aluPlus = E_aluIn1 + E_aluIn2;

   // Use a single 33 bits subtract to do subtraction and all comparisons
   // (trick borrowed from swapforth/J1)
   wire [32:0] E_aluMinus = {1'b1, ~E_aluIn2} + {1'b0,E_aluIn1} + 33'b1;
   wire        E_LT  =
                 (E_aluIn1[31] ^ E_aluIn2[31]) ? E_aluIn1[31] : E_aluMinus[32];
   wire        E_LTU = E_aluMinus[32];
   wire        E_EQ  = (E_aluMinus[31:0] == 0);

   // Flip a 32 bit word. Used by the shifter (a single shifter for
   // left and right shifts, saves silicium !)
   function [31:0] flip32;
      input [31:0] x;
      flip32 = {x[ 0], x[ 1], x[ 2], x[ 3], x[ 4], x[ 5], x[ 6], x[ 7],
		x[ 8], x[ 9], x[10], x[11], x[12], x[13], x[14], x[15],
		x[16], x[17], x[18], x[19], x[20], x[21], x[22], x[23],
		x[24], x[25], x[26], x[27], x[28], x[29], x[30], x[31]};
   endfunction

   wire [31:0] E_shifter_in =
                      (funct3(DE_instr)==3'b001) ? flip32(E_aluIn1) : E_aluIn1;

   /* verilator lint_off WIDTH */
   wire [31:0] E_shifter =
       $signed({E_arith_shift & E_aluIn1[31], E_shifter_in}) >>> E_aluIn2[4:0];
   /* verilator lint_on WIDTH */

   wire [31:0] E_leftshift = flip32(E_shifter);

   reg [31:0] E_aluOut;
   always @(*) begin
      case(funct3(DE_instr))
	3'b000: E_aluOut = E_minus ? E_aluMinus[31:0] : E_aluPlus;
	3'b001: E_aluOut = E_leftshift;
	3'b010: E_aluOut = {31'b0, E_LT};
	3'b011: E_aluOut = {31'b0, E_LTU};
	3'b100: E_aluOut = E_aluIn1 ^ E_aluIn2;
	3'b101: E_aluOut = E_shifter;
	3'b110: E_aluOut = E_aluIn1 | E_aluIn2;
	3'b111: E_aluOut = E_aluIn1 & E_aluIn2;
      endcase
   end

   /*********** [exp07] Zmmul multiplier and mac ***********************/

   // funct3[1:0]: 00 mul, 01 mulh, 10 mulhsu, 11 mulhu. Extending each
   // operand by one bit (sign or zero) lets one signed 33x33 multiplier
   // do all four.
   wire E_mulSignA = DE_instr[13] ^ DE_instr[12] |  // mulh, mulhsu
                     isMULSR(DE_instr);             // [exp10] signed x signed
   wire E_mulSignB = ~DE_instr[13] & DE_instr[12] | // mulh
                     isMULSR(DE_instr);             // [exp10]
   wire signed [32:0] E_mulA = {E_mulSignA & E_rs1[31], E_rs1};
   wire signed [32:0] E_mulB = {E_mulSignB & E_rs2[31], E_rs2};
   /* verilator lint_off UNUSED */
   wire signed [65:0] E_mulProd = E_mulA * E_mulB;
   /* verilator lint_on UNUSED */
   wire [31:0] E_mulOut = DE_instr[14]                 ? 32'b0 :          // div/rem
                          (DE_instr[13:12] == 2'b00)   ? E_mulProd[31:0] :
                                                         E_mulProd[63:32];

   // mac: funct3=000, so the multiplier zero-extends both operands.
   // That's fine, because the low 32 bits are the same either way.
   wire [31:0] E_macOut = E_rdv + E_mulProd[31:0];

   /*********** [exp10] dot4 and mulsr **********************************/

   // [exp13] dot4w4l/h: four int4 weights (nibbles 0-3 or 4-7 of rs2),
   // sign-extended to bytes, take rs2's place at dot4's multipliers
   wire [15:0] E_nib = isDOT4W4H(DE_instr) ? E_rs2[31:16] : E_rs2[15:0];
   wire [31:0] E_w4b = {{4{E_nib[15]}}, E_nib[15:12], {4{E_nib[11]}}, E_nib[11:8],
                        {4{E_nib[ 7]}}, E_nib[ 7: 4], {4{E_nib[ 3]}}, E_nib[ 3: 0]};
   wire [31:0] E_dB  = (isDOT4W4L(DE_instr) || isDOT4W4H(DE_instr)) ? E_w4b : E_rs2;

   // dot4: four 8x8 signed products of the byte lanes, an adder tree,
   // plus the accumulator (third operand)
   wire signed [15:0] E_d0 = $signed(E_rs1[ 7: 0]) * $signed(E_dB[ 7: 0]);   // [exp13] E_dB
   wire signed [15:0] E_d1 = $signed(E_rs1[15: 8]) * $signed(E_dB[15: 8]);
   wire signed [15:0] E_d2 = $signed(E_rs1[23:16]) * $signed(E_dB[23:16]);
   wire signed [15:0] E_d3 = $signed(E_rs1[31:24]) * $signed(E_dB[31:24]);
   wire signed [17:0] E_dsum = ({{2{E_d0[15]}}, E_d0} + {{2{E_d1[15]}}, E_d1}) +
                               ({{2{E_d2[15]}}, E_d2} + {{2{E_d3[15]}}, E_d3});
   wire [31:0] E_dot4Out = E_rdv + {{14{E_dsum[17]}}, E_dsum};

   // [exp13] dot8w4a4: eight 4x4 signed products (8-bit each, range
   // -56..64), an 8-input adder tree (11 bits), plus the accumulator
   wire signed [7:0] E_q0 = $signed(E_rs1[ 3: 0]) * $signed(E_rs2[ 3: 0]);
   wire signed [7:0] E_q1 = $signed(E_rs1[ 7: 4]) * $signed(E_rs2[ 7: 4]);
   wire signed [7:0] E_q2 = $signed(E_rs1[11: 8]) * $signed(E_rs2[11: 8]);
   wire signed [7:0] E_q3 = $signed(E_rs1[15:12]) * $signed(E_rs2[15:12]);
   wire signed [7:0] E_q4 = $signed(E_rs1[19:16]) * $signed(E_rs2[19:16]);
   wire signed [7:0] E_q5 = $signed(E_rs1[23:20]) * $signed(E_rs2[23:20]);
   wire signed [7:0] E_q6 = $signed(E_rs1[27:24]) * $signed(E_rs2[27:24]);
   wire signed [7:0] E_q7 = $signed(E_rs1[31:28]) * $signed(E_rs2[31:28]);
   wire signed [10:0] E_qsum =
        (({{3{E_q0[7]}}, E_q0} + {{3{E_q1[7]}}, E_q1}) + ({{3{E_q2[7]}}, E_q2} + {{3{E_q3[7]}}, E_q3})) +
        (({{3{E_q4[7]}}, E_q4} + {{3{E_q5[7]}}, E_q5}) + ({{3{E_q6[7]}}, E_q6} + {{3{E_q7[7]}}, E_q7}));
   wire [31:0] E_dot8Out = E_rdv + {{21{E_qsum[10]}}, E_qsum};

   // mulsr: 64-bit signed product (the multiplier above, in signed mode),
   // then shift by the signed amount in rs3 with round-half-up
   wire signed [63:0] E_p64   = E_mulProd[63:0];
   wire signed [31:0] E_sh    = E_rdv;                      // rs3
   wire [31:0]        E_shneg = -E_sh;
   wire               E_shL   = (E_sh <= 0);                // left shift by -rs3
   wire               E_shBig = E_shL ? (E_shneg >= 32'd64) : (E_sh >= 32'sd63);
   wire [5:0]         E_n     = E_shL ? E_shneg[5:0] : E_sh[5:0];
   wire signed [63:0] E_rnd   = E_shL ? 64'sd0 : (64'sd1 <<< (E_n - 6'd1));
   /* verilator lint_off UNUSED */ // rd keeps the low 32 bits
   wire signed [63:0] E_shOut = E_shL ? (E_p64 <<< E_n) : ((E_p64 + E_rnd) >>> E_n);
   /* verilator lint_on UNUSED */
   wire [31:0] E_mulsrOut = E_shBig ? 32'd0 : E_shOut[31:0];

   /*********** Branch, JAL, JALR ***********************************/

   reg E_takeBranch;
   always @(*) begin
      case (funct3(DE_instr))
	3'b000: E_takeBranch = E_EQ;
	3'b001: E_takeBranch = !E_EQ;
	3'b100: E_takeBranch = E_LT;
	3'b101: E_takeBranch = !E_LT;
	3'b110: E_takeBranch = E_LTU;
	3'b111: E_takeBranch = !E_LTU;
	default: E_takeBranch = 1'b0;
      endcase
   end

   // Jump if mispredicted branch or JALR

`ifdef BENCH
   integer nbBranch = 0;
   integer nbPredictOk = 0;
   integer nbTaken = 0;
   integer nbPredictTaken = 0;
`endif

   wire E_JumpOrBranch = (
         isJALR(DE_instr) ||
         (isBranch(DE_instr) && (E_takeBranch^DE_predictBranch))
   );

   wire [31:0] E_JumpOrBranchAddr =
	isBranch(DE_instr) ?
                     (DE_PC + (DE_predictBranch ? 4 : Bimm(DE_instr))) :
	/* JALR */   {E_aluPlus[31:1],1'b0} ;

   /*********** [exp08] vector unit hand-off **************************/

   wire        vu_idle, vu_done, vu_xwe;
   wire [31:0] vu_xdata;
   wire [31:0] vu_addr, vu_wdata;
   wire [3:0]  vu_wmask;
   wire        vu_rstrb;

   // E holds a vector instruction that hasn't finished: freeze F, D, E
   wire E_vecBusy = isVEC(DE_instr) && !vu_done;

   vu vector_unit (
      .clk(clk), .reset_n(resetn),
      .start(isVEC(DE_instr) && vu_idle), .instr(DE_instr), .xs1_in(E_rs1),
      .done(vu_done), .xwe(vu_xwe), .xdata(vu_xdata),
      .illegal(illegal), .idle(vu_idle),
      .mem_addr(vu_addr), .mem_wdata(vu_wdata), .mem_wmask(vu_wmask),
      .mem_rstrb(vu_rstrb), .mem_rdata(d_rdata),
      .mem_rbusy(1'b0), .mem_wbusy(1'b0)
   );

   // a vector instruction leaving E: zero rd unless the unit returns a scalar
   wire [31:0] E_instrOut = isVEC(DE_instr) && !vu_xwe ?
                            {DE_instr[31:12], 5'd0, DE_instr[6:0]} : DE_instr;

   wire [31:0] E_result =
	isVEC(DE_instr)                      ? vu_xdata               : // [exp08]
	isDOT8W4A4(DE_instr)                 ? E_dot8Out              : // [exp13]
	isDOTX(DE_instr)                     ? E_dot4Out              : // [exp10][exp13] dot4, dot4w4l/h
	isMULSR(DE_instr)                    ? E_mulsrOut             : // [exp10]
	isMAC(DE_instr)                      ? E_macOut               : // [exp07]
	isMULDIV(DE_instr)                   ? E_mulOut               : // [exp07]
	(isJAL(DE_instr) | isJALR(DE_instr)) ? DE_PC+4                :
	isLUI(DE_instr)                      ? Uimm(DE_instr)         :
	isAUIPC(DE_instr)                    ? DE_PC + Uimm(DE_instr) :
        E_aluOut                                                      ;

   /**************************************************************/

   always @(posedge clk) begin
      EM_PC      <= DE_PC;
      EM_instr   <= E_vecBusy ? NOP : E_instrOut;   // [exp08] bubble while busy
      EM_rs2     <= E_rs2;
      EM_Eresult <= E_result;
      EM_addr    <= isStore(DE_instr) ? E_rs1 + Simm(DE_instr) :
                                        E_rs1 + Iimm(DE_instr) ;
      EM_JumpOrBranchNow <= E_JumpOrBranch && !E_vecBusy;  // [exp08]
      EM_JumpOrBranchAddr <= E_JumpOrBranchAddr;
      if(!resetn) begin                          // [exp06]
	 EM_instr <= NOP;
	 EM_JumpOrBranchNow <= 1'b0;
      end
   end

`ifdef BENCH
   always @(posedge clk) begin
      if(isBranch(DE_instr)) begin
	 nbBranch <= nbBranch + 1;
	 if(E_takeBranch == DE_predictBranch) begin
	    nbPredictOk <= nbPredictOk + 1;
	 end
	 if(E_takeBranch) begin
	    nbTaken <= nbTaken + 1;
	 end
	 if(DE_predictBranch) begin
	    nbPredictTaken <= nbPredictTaken + 1;
	 end
      end
   end
`endif


   assign halt = resetn & isEBREAK(DE_instr);

/******************************************************************************/
   reg [31:0] EM_PC;
   reg [31:0] EM_instr;
   reg [31:0] EM_rs2;
   reg [31:0] EM_Eresult;
   reg [31:0] EM_addr;
   reg        EM_JumpOrBranchNow;
   reg [31:0] EM_JumpOrBranchAddr;
/******************************************************************************/

                     /*** M: Memory ***/

   wire [2:0] M_funct3 = funct3(EM_instr);
   wire M_isB = (M_funct3[1:0] == 2'b00);
   wire M_isH = (M_funct3[1:0] == 2'b01);

   /*************** STORE **************************/

   wire [31:0] M_STORE_data;
   assign M_STORE_data[ 7: 0] = EM_rs2[7:0];
   assign M_STORE_data[15: 8] = EM_addr[0] ? EM_rs2[7:0]  : EM_rs2[15: 8] ;
   assign M_STORE_data[23:16] = EM_addr[1] ? EM_rs2[7:0]  : EM_rs2[23:16] ;
   assign M_STORE_data[31:24] = EM_addr[0] ? EM_rs2[7:0]  :
			        EM_addr[1] ? EM_rs2[15:8] : EM_rs2[31:24] ;

   // The memory write mask:
   //    1111                     if writing a word
   //    0011 or 1100             if writing a halfword
   //                                (depending on EM_addr[1])
   //    0001, 0010, 0100 or 1000 if writing a byte
   //                                (depending on EM_addr[1:0])

   wire [3:0] M_STORE_wmask = M_isB ?
	                     (EM_addr[1] ?
		                (EM_addr[0] ? 4'b1000 : 4'b0100) :
		                (EM_addr[0] ? 4'b0010 : 4'b0001)
                             ) :
	                     M_isH ? (EM_addr[1] ? 4'b1100 : 4'b0011) :
                                      4'b1111 ;


   // [exp06] DATARAM and the IO page are now the bench, through the D
   // port. The RAM registers the load data, so it arrives in W, exactly
   // like MW_Mdata <= DATARAM[...] did.
   // [exp08] the vector unit owns the D port whenever it isn't idle (M
   // holds a bubble then)
   assign d_addr  = !vu_idle ? vu_addr  : EM_addr;
   assign d_wdata = !vu_idle ? vu_wdata : M_STORE_data;
   assign d_wmask = !vu_idle ? vu_wmask : {4{isStore(EM_instr)}} & M_STORE_wmask;
   assign d_rstrb = !vu_idle ? vu_rstrb : isLoad(EM_instr);

   always @(posedge clk) begin
      MW_PC        <= EM_PC;
      MW_instr     <= EM_instr;
      MW_Eresult   <= EM_Eresult;
      MW_addr      <= EM_addr;
      // [exp06] was '=' (blocking) in this clocked block: a race with the
      // register-file write, which reads MW_CSRresult via wbData on the
      // same edge. '<=' makes it a proper pipeline register.
      case(csrId(EM_instr))
	2'b00: MW_CSRresult <= cycle[31:0];
	2'b10: MW_CSRresult <= cycle[63:32];
	2'b01: MW_CSRresult <= instret[31:0];
	2'b11: MW_CSRresult <= instret[63:32];
      endcase
      if(!resetn) begin
	 instret <= 0;
	 MW_instr <= NOP;                        // [exp06]
      end else if(MW_instr != NOP) begin
	 instret <= instret + 1;
      end
   end

/******************************************************************************/
   reg [31:0] MW_PC;
   reg [31:0] MW_instr;
   reg [31:0] MW_Eresult;
   reg [31:0] MW_addr;
   wire [31:0] MW_Mdata = d_rdata;              // [exp06] the RAM's output register
   reg [31:0] MW_CSRresult;
/******************************************************************************/

                     /*** W: WriteBack ***/

   wire [2:0] W_funct3 = funct3(MW_instr);
   wire W_isB = (W_funct3[1:0] == 2'b00);
   wire W_isH = (W_funct3[1:0] == 2'b01);
   wire W_sext = !W_funct3[2];

   /*************** LOAD ****************************/

   wire [15:0] W_LOAD_H=MW_addr[1] ? MW_Mdata[31:16]: MW_Mdata[15:0];
   wire  [7:0] W_LOAD_B=MW_addr[0] ? W_LOAD_H[15:8] : W_LOAD_H[7:0];
   wire        W_LOAD_sign=W_sext & (W_isB ? W_LOAD_B[7] : W_LOAD_H[15]);

   wire [31:0] W_Mresult = W_isB ? {{24{W_LOAD_sign}},W_LOAD_B} :
	                   W_isH ? {{16{W_LOAD_sign}},W_LOAD_H} :
                                                      MW_Mdata ;

   assign wbData =
	       isLoad(MW_instr)  ? W_Mresult :           // [exp06] no IO page
	       isCSRRS(MW_instr) ? MW_CSRresult :
	       MW_Eresult;

   assign wbEnable = writesRd(MW_instr) && rdId(MW_instr) != 0;
   assign wbRdId = rdId(MW_instr);

/******************************************************************************/

   // Not testing that rdId(DE_instr) != 0 because in general one
   // does not Load to zero ! (idem for CSRRS).
   wire rs1Hazard = readsRs1(FD_instr) && (rs1Id(FD_instr) == rdId(DE_instr)) ;
   wire rs2Hazard = readsRs2(FD_instr) && (rs2Id(FD_instr) == rdId(DE_instr)) ;
   wire rdHazard  = readsRd(FD_instr)  && (r3Id(FD_instr)  == rdId(DE_instr)) ; // [exp07][exp10]

   wire dataHazard = !FD_nop  &&
                     (isLoad(DE_instr)||isCSRRS(DE_instr)) &&
                     (rs1Hazard || rs2Hazard || rdHazard);          // [exp07]

   assign F_stall = dataHazard | halt | E_vecBusy;   // [exp08]
   assign D_stall = dataHazard | halt | E_vecBusy;   // [exp08]

   assign D_flush = E_JumpOrBranch;
   assign E_flush = E_JumpOrBranch | dataHazard;

/******************************************************************************/

`ifdef BENCH
   /* verilator lint_off WIDTH */
   always @(posedge clk) begin
      if(halt) begin
	 $display("Branches predict OK =%0d\%%",nbPredictOk*100/nbBranch);
	 $display("Taken branches      =%0d\%%",nbTaken*100/nbBranch);
	 $display("Not taken branches  =%0d\%%",(nbBranch-nbTaken)*100/nbBranch);
	 $display("Predict taken       =%0d\%%",nbPredictTaken*100/nbBranch);
	 $display("CPI                 =%0f",(cycle*1.0)/(instret*1.0));
	 $finish();
      end
   end
   /* verilator lint_on WIDTH */
`endif

`ifdef VERBOSE
   always @(posedge clk) begin
      if(resetn & !halt) begin
	 $write("D_JoB=%d E_JoB=%d  D_flush=%d E_flush=%d\n", D_JumpOrBranchNow, EM_JumpOrBranchNow, D_flush, E_flush);

	 $write("[W] PC=%h ", MW_PC);
	 $write("     ");
	 riscv_disasm(MW_instr,MW_PC);
	 if(wbEnable) $write("    x%0d <- 0x%0h",rdId(MW_instr),wbData);
	 $write("\n");

	 $write("[M] PC=%h ", EM_PC);
	 $write("     ");
	 riscv_disasm(EM_instr,EM_PC);
	 $write("\n");

	 $write("[E] PC=%h ", DE_PC);
	 $write("     ");
	 riscv_disasm(DE_instr,DE_PC);
	 if(DE_instr != NOP) begin
	    $write("  rs1=0x%h  rs2=0x%h  ",DE_rs1, DE_rs2);
	    if(isBranch(DE_instr)) begin
	       $write(" taken:%0d  prediction OK:%0d",
		      E_takeBranch,
		      (E_takeBranch == DE_predictBranch) ? 1 : 0
               );
	    end
	 end
	 $write("\n");

	 $write("[D] PC=%h ", FD_PC);
	 $write("[%s%s] ",dataHazard && rs1Hazard?"*":" ", dataHazard && rs2Hazard?"*":" ");
	 riscv_disasm(FD_nop ? NOP : FD_instr,FD_PC);
	 if(isBranch(FD_instr)) begin
	    $write(" predict taken:%0d",D_predictBranch);
	 end
	 $write("\n");

	 $write("[F] PC=%h ", F_PC);
	 if(D_JumpOrBranchNow) $write(" PC <- [D] 0x%0h",D_JumpOrBranchAddr);
	 if(EM_JumpOrBranchNow) $write(" PC <- [E] 0x%0h",EM_JumpOrBranchAddr);
	 $write("\n");

	 $display("");
      end
   end
`endif


/******************************************************************************/

endmodule


// [exp06] SOC module removed: the lab bench (common/sim/soc_h.v) replaces it.

`default_nettype wire

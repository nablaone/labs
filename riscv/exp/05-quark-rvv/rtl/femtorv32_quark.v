/*******************************************************************/
// FemtoRV32, a collection of minimalistic RISC-V RV32 cores.
// This version: The "Quark", the most elementary version of FemtoRV32.
//             A single VERILOG file, compact & understandable code.
//             (200 lines of code, 400 lines counting comments)
//
// Instruction set: RV32I + RDCYCLES
//
// Parameters:
//  Reset address can be defined using RESET_ADDR (default is 0).
//
//  The ADDR_WIDTH parameter lets you define the width of the internal
//  address bus (and address computation logic).
//
// Macros:
//    optionally one may define NRV_IS_IO_ADDR(addr), that is supposed to:
//              evaluate to 1 if addr is in mapped IO space,
//              evaluate to 0 otherwise
//    (additional wait states are used when in IO space).
//    If left undefined, wait states are always used.
//
//    NRV_COUNTER_WIDTH may be defined to reduce the number of bits used
//    by the ticks counter. If not defined, a 32-bits counter is generated.
//    (reducing its width may be useful for space-constrained designs).
//
//    NRV_TWOLEVEL_SHIFTER may be defined to make shift operations faster
//    (uses a two-level shifter inspired by picorv32).
//
// Bruno Levy, Matthias Koch, 2020-2021
/*******************************************************************/
//
// labs/riscv experiment 03: RV32I + Zmmul (the multiply half of the M
// extension): mul, mulh, mulhsu, mulhu. Build firmware with
// -march=rv32i_zmmul.
//
// The multiplier is one combinational 33x33 signed multiply: rs1 and rs2
// are sign- or zero-extended to 33 bits, so the same signed multiplier
// covers signed x signed, signed x unsigned and unsigned x unsigned.
// mul takes the low 32 bits of the 66-bit product, the mulh* ops take
// bits 63:32. It costs no extra cycle: rs1/rs2 are registers loaded in
// WAIT_INSTR, so the product settles during EXECUTE, like the adder's
// result does. (On an FPGA that's a long combinational path. Yosys maps
// it onto DSP blocks; if timing fails, pipeline it or go bit-serial.)
//
// div/divu/rem/remu (funct3 = 1xx) are not in Zmmul. Quark has no
// illegal-instruction trap, so they write 0 to rd.
//
// Changes against vendor/femtorv32/femtorv32_quark.v are marked [exp03].
/*******************************************************************/
//
// labs/riscv experiment 04: 03 + a custom multiply-accumulate
//
//   mac rd, rs1, rs2     rd = rd + rs1 * rs2   (low 32 bits)
//   custom-0 (opcode 0x0B), R-type, funct3=000, funct7=0000000
//   e.g. mac a0, a1, a2 = 0x00c5850b
//
// rd is both source and destination, so the register file needs a third
// read: rdVal is read in WAIT_INSTR, in the same cycle as rs1 and rs2.
// In simulation that's free. On an FPGA it's a third copy of the
// register-file RAM (an iCE40 has one read port per BRAM). The product
// reuses the 03 multiplier, and the add is a new 32-bit adder. Still
// 3 cycles, like any ALU op.
//
// Other custom-0 funct3 values are NOPs (no write-back).
// Changes for 04 are marked [exp04].
/*******************************************************************/
//
// labs/riscv experiment 05: 04 + a vector unit (vu.v), a minimal RVV 1.0
// subset with VLEN=128. Quark decodes OP-V (1010111), LOAD-FP
// (0000111) and STORE-FP (0100111) as vector instructions, hands them to
// the vector unit in EXECUTE (start pulse, instruction, x[rs1]) and waits
// in a new state, VEC_WAIT. While it waits, the vector unit owns the
// memory bus. On 'done' Quark writes rd if the vector unit asks for it
// (vsetvli, vmv.x.s) and fetches the next instruction. Unsupported vector
// instructions raise the new 'illegal' output.
// Changes for 05 are marked [exp05].
/*******************************************************************/

// Firmware generation flags for this processor
`define NRV_ARCH     "rv32i"
`define NRV_ABI      "ilp32"
`define NRV_OPTIMIZE "-Os"

module FemtoRV32(
   input 	 clk,

   output [31:0] mem_addr,  // address bus
   output [31:0] mem_wdata, // data to be written
   output [3:0]  mem_wmask, // write mask for the 4 bytes of each word
   input [31:0]  mem_rdata, // input lines for both data and instr
   output 	 mem_rstrb, // active to initiate memory read (used by IO)
   input 	 mem_rbusy, // asserted if memory is busy reading value
   input 	 mem_wbusy, // asserted if memory is busy writing value

   input 	 reset,     // set to 0 to reset the processor

   output 	 illegal    // [exp05] unsupported vector instruction seen
);

   parameter RESET_ADDR       = 32'h00000000;
   parameter ADDR_WIDTH       = 24;

 /***************************************************************************/
 // Instruction decoding.
 /***************************************************************************/

 // Extracts rd,rs1,rs2,funct3,imm and opcode from instruction.
 // Reference: Table page 104 of:
 // https://content.riscv.org/wp-content/uploads/2017/05/riscv-spec-v2.2.pdf

 // The destination register
 wire [4:0] rdId = instr[11:7];

 // The ALU function, decoded in 1-hot form (doing so reduces LUT count)
 // It is used as follows: funct3Is[val] <=> funct3 == val
 (* onehot *)
 wire [7:0] funct3Is = 8'b00000001 << instr[14:12];

 // The five immediate formats, see RiscV reference (link above), Fig. 2.4 p. 12
 wire [31:0] Uimm = {    instr[31],   instr[30:12], {12{1'b0}}};
 wire [31:0] Iimm = {{21{instr[31]}}, instr[30:20]};
 /* verilator lint_off UNUSED */ // MSBs of SBJimms are not used by addr adder.
 wire [31:0] Simm = {{21{instr[31]}}, instr[30:25],instr[11:7]};
 wire [31:0] Bimm = {{20{instr[31]}}, instr[7],instr[30:25],instr[11:8],1'b0};
 wire [31:0] Jimm = {{12{instr[31]}}, instr[19:12],instr[20],instr[30:21],1'b0};
 /* verilator lint_on UNUSED */

   // Base RISC-V (RV32I) has only 10 different instructions !
   wire isLoad    =  (instr[6:2] == 5'b00000); // rd <- mem[rs1+Iimm]
   wire isALUimm  =  (instr[6:2] == 5'b00100); // rd <- rs1 OP Iimm
   wire isStore   =  (instr[6:2] == 5'b01000); // mem[rs1+Simm] <- rs2
   wire isALUreg  =  (instr[6:2] == 5'b01100); // rd <- rs1 OP rs2
   wire isSYSTEM  =  (instr[6:2] == 5'b11100); // rd <- cycles
   // [exp04] The original decodes JAL from instr[3] alone, and every
   // custom-0..3 opcode has that bit set too (same fix as exp 02).
   wire isJAL     =  (instr[6:2] == 5'b11011); // rd <- PC+4; PC<-PC+Jimm
   wire isJALR    =  (instr[6:2] == 5'b11001); // rd <- PC+4; PC<-rs1+Iimm
   wire isLUI     =  (instr[6:2] == 5'b01101); // rd <- Uimm
   wire isAUIPC   =  (instr[6:2] == 5'b00101); // rd <- PC + Uimm
   wire isBranch  =  (instr[6:2] == 5'b11000); // if(rs1 OP rs2) PC<-PC+Bimm

   wire isALU = isALUimm | isALUreg;

   // [exp03] M-extension instructions are ALUreg (opcode 0110011) with
   // funct7 = 0000001. Bit 25 is funct7[0]. It has to be ANDed with
   // isALUreg: in ALUimm instructions, bit 25 is part of the immediate.
   wire isMULDIV  = isALUreg & instr[25];

   // [exp04] custom-0 decode
   wire isCUSTOM0 = (instr[6:2] == 5'b00010);
   wire isMAC     = isCUSTOM0 & funct3Is[0];   // mac rd, rs1, rs2

   // [exp05] vector instructions: OP-V, and LOAD-FP/STORE-FP, which hold
   // the vector loads and stores. There is no scalar FP, so all of these
   // go to the vector unit, which flags the scalar-FP widths as illegal.
   wire isVEC     = (instr[6:2] == 5'b10101) | (instr[6:2] == 5'b00001) |
                    (instr[6:2] == 5'b01001);

   /***************************************************************************/
   // The register file.
   /***************************************************************************/

   reg [31:0] rs1;
   reg [31:0] rs2;
   reg [31:0] rdVal;   // [exp04] third read port: current value of rd, for mac
   
   (* no_rw_check *)
   reg [31:0] registerFile [31:0];

   always @(posedge clk) begin
     if (writeBack)
       if (rdId != 0)
         registerFile[rdId] <= writeBackData;
   end

   /***************************************************************************/
   // The ALU. Does operations and tests combinatorially, except shifts.
   /***************************************************************************/

   // First ALU source, always rs1
   wire [31:0] aluIn1 = rs1;

   // Second ALU source, depends on opcode:
   //    ALUreg, Branch:     rs2
   //    ALUimm, Load, JALR: Iimm
   wire [31:0] aluIn2 = isALUreg | isBranch ? rs2 : Iimm;

   reg  [31:0] aluReg;       // The internal register of the ALU, used by shift.
   reg  [4:0]  aluShamt;     // Current shift amount.

   wire aluBusy = |aluShamt; // ALU is busy if shift amount is non-zero.
   wire aluWr;               // ALU write strobe, starts shifting.

   // The adder is used by both arithmetic instructions and JALR.
   wire [31:0] aluPlus = aluIn1 + aluIn2;

   // Use a single 33 bits subtract to do subtraction and all comparisons
   // (trick borrowed from swapforth/J1)
   wire [32:0] aluMinus = {1'b1, ~aluIn2} + {1'b0,aluIn1} + 33'b1;
   wire        LT  = (aluIn1[31] ^ aluIn2[31]) ? aluIn1[31] : aluMinus[32];
   wire        LTU = aluMinus[32];
   wire        EQ  = (aluMinus[31:0] == 0);

   // Notes:
   // - instr[30] is 1 for SUB and 0 for ADD
   // - for SUB, need to test also instr[5] to discriminate ADDI:
   //    (1 for ADD/SUB, 0 for ADDI, and Iimm used by ADDI overlaps bit 30 !)
   // - instr[30] is 1 for SRA (do sign extension) and 0 for SRL

   // [exp03] the multiplier. funct3[1:0]: 00 mul, 01 mulh, 10 mulhsu, 11 mulhu
   wire mulSignA = instr[13] ^ instr[12];       // mulh, mulhsu: rs1 signed
   wire mulSignB = ~instr[13] & instr[12];      // mulh:         rs2 signed
   wire signed [32:0] mulA = {mulSignA & aluIn1[31], aluIn1};
   wire signed [32:0] mulB = {mulSignB & rs2[31],    rs2};
   /* verilator lint_off UNUSED */ // bits 65:64 are only sign extension
   wire signed [65:0] mulProd = mulA * mulB;
   /* verilator lint_on UNUSED */
   wire [31:0] mulOut = instr[14]               ? 32'b0          : // div/rem: not in Zmmul
                        (instr[13:12] == 2'b00) ? mulProd[31:0]  : // mul
                                                  mulProd[63:32];  // mulh, mulhsu, mulhu

   // [exp03] original ALU output, renamed; the M ops are muxed in after it
   wire [31:0] aluOutI =
     (funct3Is[0]  ? instr[30] & instr[5] ? aluMinus[31:0] : aluPlus : 32'b0) |
     (funct3Is[2]  ? {31'b0, LT}                                     : 32'b0) |
     (funct3Is[3]  ? {31'b0, LTU}                                    : 32'b0) |
     (funct3Is[4]  ? aluIn1 ^ aluIn2                                 : 32'b0) |
     (funct3Is[6]  ? aluIn1 | aluIn2                                 : 32'b0) |
     (funct3Is[7]  ? aluIn1 & aluIn2                                 : 32'b0) |
     (funct3IsShift ? aluReg                                         : 32'b0) ;

   wire [31:0] aluOut = isMULDIV ? mulOut : aluOutI;   // [exp03]

   wire funct3IsShift = funct3Is[1] | funct3Is[5];

   // [exp03] mulh (funct3=001) and divu (101) share their funct3 with
   // SLL and SRL/SRA. Without this gate they would start the serial
   // shifter and wait for it.
   wire isShift = funct3IsShift & ~isMULDIV;

   always @(posedge clk) begin
      if(aluWr) begin
         if (isShift) begin  // SLL, SRA, SRL   [exp03] was funct3IsShift
	    aluReg <= aluIn1;
	    aluShamt <= aluIn2[4:0];
	 end
      end

`ifdef NRV_TWOLEVEL_SHIFTER
      else if(|aluShamt[4:2]) begin // Shift by 4
         aluShamt <= aluShamt - 4;
	 aluReg <= funct3Is[1] ? aluReg << 4 :
		   {{4{instr[30] & aluReg[31]}}, aluReg[31:4]};
      end  else
`endif
      // Compact form of:
      // funct3=001              -> SLL  (aluReg <= aluReg << 1)
      // funct3=101 &  instr[30] -> SRA  (aluReg <= {aluReg[31], aluReg[31:1]})
      // funct3=101 & !instr[30] -> SRL  (aluReg <= {1'b0,       aluReg[31:1]})

      if (|aluShamt) begin
         aluShamt <= aluShamt - 1;
	 aluReg <= funct3Is[1] ? aluReg << 1 :              // SLL
		   {instr[30] & aluReg[31], aluReg[31:1]};  // SRA,SRL
      end
   end

   /***************************************************************************/
   // The predicate for conditional branches.
   /***************************************************************************/

   wire predicate =
        funct3Is[0] &  EQ  | // BEQ
        funct3Is[1] & !EQ  | // BNE
        funct3Is[4] &  LT  | // BLT
        funct3Is[5] & !LT  | // BGE
        funct3Is[6] &  LTU | // BLTU
        funct3Is[7] & !LTU ; // BGEU

   /***************************************************************************/
   // Program counter and branch target computation.
   /***************************************************************************/

   reg  [ADDR_WIDTH-1:0] PC; // The program counter.
   reg  [31:2] instr;        // Latched instruction. Note that bits 0 and 1 are
                             // ignored (not used in RV32I base instr set).

   wire [ADDR_WIDTH-1:0] PCplus4 = PC + 4;

   // An adder used to compute branch address, JAL address and AUIPC.
   // branch->PC+Bimm    AUIPC->PC+Uimm    JAL->PC+Jimm
   // Equivalent to PCplusImm = PC + (isJAL ? Jimm : isAUIPC ? Uimm : Bimm)
   wire [ADDR_WIDTH-1:0] PCplusImm = PC + ( instr[3] ? Jimm[ADDR_WIDTH-1:0] :
					    instr[4] ? Uimm[ADDR_WIDTH-1:0] :
					               Bimm[ADDR_WIDTH-1:0] );

   // A separate adder to compute the destination of load/store.
   // testing instr[5] is equivalent to testing isStore in this context.
   wire [ADDR_WIDTH-1:0] loadstore_addr = rs1[ADDR_WIDTH-1:0] +
		   (instr[5] ? Simm[ADDR_WIDTH-1:0] : Iimm[ADDR_WIDTH-1:0]);

   /* verilator lint_off WIDTH */
   // internal address registers and cycles counter may have less than 
   // 32 bits, so we deactivate width test for mem_addr and writeBackData

   // [exp05] in VEC_WAIT the vector unit drives the bus
   assign mem_addr = state[WAIT_INSTR_bit] | state[FETCH_INSTR_bit] ? PC :
		     state[VEC_WAIT_bit]                           ? vu_addr :
		                                                     loadstore_addr ;

   /***************************************************************************/
   // The value written back to the register file.
   /***************************************************************************/

   // [exp04] mac: accumulator + product. funct3=000 makes the 03
   // multiplier zero-extend both operands, which is fine: the low 32 bits
   // of a product are the same for signed and unsigned.
   wire [31:0] macOut = rdVal + mulProd[31:0];

   wire [31:0] writeBackData  =
      (isVEC               ? vu_xdata   : 32'b0) |  // [exp05] vsetvli, vmv.x.s
      (isMAC               ? macOut     : 32'b0) |  // [exp04] mac
      (isSYSTEM            ? cycles     : 32'b0) |  // SYSTEM
      (isLUI               ? Uimm       : 32'b0) |  // LUI
      (isALU               ? aluOut     : 32'b0) |  // ALUreg, ALUimm
      (isAUIPC             ? PCplusImm  : 32'b0) |  // AUIPC
      (isJALR   | isJAL    ? PCplus4    : 32'b0) |  // JAL, JALR
      (isLoad              ? LOAD_data  : 32'b0) ;  // Load
      
   /* verilator lint_on WIDTH */


   /***************************************************************************/
   // LOAD/STORE
   /***************************************************************************/

   // All memory accesses are aligned on 32 bits boundary. For this
   // reason, we need some circuitry that does unaligned halfword
   // and byte load/store, based on:
   // - funct3[1:0]:  00->byte 01->halfword 10->word
   // - mem_addr[1:0]: indicates which byte/halfword is accessed

   wire mem_byteAccess     = instr[13:12] == 2'b00; // funct3[1:0] == 2'b00;
   wire mem_halfwordAccess = instr[13:12] == 2'b01; // funct3[1:0] == 2'b01;

   // LOAD, in addition to funct3[1:0], LOAD depends on:
   // - funct3[2] (instr[14]): 0->do sign expansion   1->no sign expansion

   wire LOAD_sign =
	!instr[14] & (mem_byteAccess ? LOAD_byte[7] : LOAD_halfword[15]);

   wire [31:0] LOAD_data =
         mem_byteAccess ? {{24{LOAD_sign}},     LOAD_byte} :
     mem_halfwordAccess ? {{16{LOAD_sign}}, LOAD_halfword} :
                          mem_rdata ;

   wire [15:0] LOAD_halfword =
	       loadstore_addr[1] ? mem_rdata[31:16] : mem_rdata[15:0];

   wire  [7:0] LOAD_byte =
	       loadstore_addr[0] ? LOAD_halfword[15:8] : LOAD_halfword[7:0];

   // STORE

   // [exp05] scalar store data renamed st_wdata, muxed with the vector unit's
   wire [31:0] st_wdata;
   assign st_wdata[ 7: 0] = rs2[7:0];
   assign st_wdata[15: 8] = loadstore_addr[0] ? rs2[7:0]  : rs2[15: 8];
   assign st_wdata[23:16] = loadstore_addr[1] ? rs2[7:0]  : rs2[23:16];
   assign st_wdata[31:24] = loadstore_addr[0] ? rs2[7:0]  :
			     loadstore_addr[1] ? rs2[15:8] : rs2[31:24];
   assign mem_wdata = state[VEC_WAIT_bit] ? vu_wdata : st_wdata;

   // The memory write mask:
   //    1111                     if writing a word
   //    0011 or 1100             if writing a halfword
   //                                (depending on loadstore_addr[1])
   //    0001, 0010, 0100 or 1000 if writing a byte
   //                                (depending on loadstore_addr[1:0])

   wire [3:0] STORE_wmask =
	      mem_byteAccess      ?
	            (loadstore_addr[1] ?
		          (loadstore_addr[0] ? 4'b1000 : 4'b0100) :
		          (loadstore_addr[0] ? 4'b0010 : 4'b0001)
                    ) :
	      mem_halfwordAccess ?
	            (loadstore_addr[1] ? 4'b1100 : 4'b0011) :
              4'b1111;

   /*************************************************************************/
   // And, last but not least, the state machine.
   /*************************************************************************/

   localparam FETCH_INSTR_bit     = 0;
   localparam WAIT_INSTR_bit      = 1;
   localparam EXECUTE_bit         = 2;
   localparam WAIT_ALU_OR_MEM_bit = 3;
   localparam VEC_WAIT_bit        = 4;  // [exp05] vector unit busy
   localparam NB_STATES           = 5;

   localparam FETCH_INSTR     = 1 << FETCH_INSTR_bit;
   localparam WAIT_INSTR      = 1 << WAIT_INSTR_bit;
   localparam EXECUTE         = 1 << EXECUTE_bit;
   localparam WAIT_ALU_OR_MEM = 1 << WAIT_ALU_OR_MEM_bit;
   localparam VEC_WAIT        = 1 << VEC_WAIT_bit;     // [exp05]

   (* onehot *)
   reg [NB_STATES-1:0] state;

   // The signals (internal and external) that are determined
   // combinatorially from state and other signals.

   // register write-back enable.
   // [exp04] custom-0 writes rd only for mac
   // [exp05] vector instructions write rd only when the vector unit
   // finishes and asks for it
   wire writeBack = ~(isBranch | isStore | isCUSTOM0 & ~isMAC | isVEC) &
	            (state[EXECUTE_bit] | state[WAIT_ALU_OR_MEM_bit]) |
		    state[VEC_WAIT_bit] & vu_done & vu_xwe;

   // The memory-read signal.
   assign mem_rstrb = state[EXECUTE_bit] & isLoad | state[FETCH_INSTR_bit] |
		      state[VEC_WAIT_bit] & vu_rstrb;      // [exp05]

   // The mask for memory-write.
   assign mem_wmask = {4{state[EXECUTE_bit] & isStore}} & STORE_wmask |
		      {4{state[VEC_WAIT_bit]}} & vu_wmask; // [exp05]

   // [exp05] the vector unit
   wire [31:0] vu_addr, vu_wdata, vu_xdata;
   wire [3:0]  vu_wmask;
   wire        vu_rstrb, vu_done, vu_xwe;

   vu vector_unit (
      .clk(clk), .reset_n(reset),
      .start(state[EXECUTE_bit] & isVEC),
      .instr({instr, 2'b11}), .xs1_in(rs1),
      .done(vu_done), .xwe(vu_xwe), .xdata(vu_xdata), .illegal(illegal),
      .mem_addr(vu_addr), .mem_wdata(vu_wdata), .mem_wmask(vu_wmask),
      .mem_rstrb(vu_rstrb), .mem_rdata(mem_rdata),
      .mem_rbusy(mem_rbusy), .mem_wbusy(mem_wbusy)
   );

   // aluWr starts computation (shifts) in the ALU.
   assign aluWr = state[EXECUTE_bit] & isALU;

   wire jumpToPCplusImm = isJAL | (isBranch & predicate);
`ifdef NRV_IS_IO_ADDR
   wire needToWait = isLoad |
		     isStore  & `NRV_IS_IO_ADDR(mem_addr) |
		     isALU & isShift;   // [exp03] was funct3IsShift
`else
   wire needToWait = isLoad | isStore | isALU & isShift;   // [exp03] was funct3IsShift
`endif

   always @(posedge clk) begin
      if(!reset) begin
         state      <= WAIT_ALU_OR_MEM; // Just waiting for !mem_wbusy
         PC         <= RESET_ADDR[ADDR_WIDTH-1:0];
      end else

      // See note [1] at the end of this file.
      (* parallel_case *)
      case(1'b1)

        state[WAIT_INSTR_bit]: begin
           if(!mem_rbusy) begin // may be high when executing from SPI flash
              rs1 <= registerFile[mem_rdata[19:15]];
              rs2 <= registerFile[mem_rdata[24:20]];
              rdVal <= registerFile[mem_rdata[11:7]];   // [exp04]
              instr <= mem_rdata[31:2]; // Bits 0 and 1 are ignored (see
              state <= EXECUTE;         // also the declaration of instr).
           end
        end

        state[EXECUTE_bit]: begin
           PC <= isJALR          ? {aluPlus[ADDR_WIDTH-1:1],1'b0} :
                 jumpToPCplusImm ? PCplusImm :
                 PCplus4;
	   state <= isVEC      ? VEC_WAIT :                 // [exp05]
		    needToWait ? WAIT_ALU_OR_MEM : FETCH_INSTR;
        end

        // [exp05] wait for the vector unit
        state[VEC_WAIT_bit]: begin
           if(vu_done) state <= FETCH_INSTR;
        end

        state[WAIT_ALU_OR_MEM_bit]: begin
           if(!aluBusy & !mem_rbusy & !mem_wbusy) state <= FETCH_INSTR;
        end

        default: begin // FETCH_INSTR
          state <= WAIT_INSTR;
        end

      endcase
   end

   /***************************************************************************/
   // Cycle counter
   /***************************************************************************/

`ifdef NRV_COUNTER_WIDTH
   reg [`NRV_COUNTER_WIDTH-1:0]  cycles;
`else
   reg [31:0]  cycles;
`endif
   always @(posedge clk) cycles <= cycles + 1;

`ifdef BENCH
   initial begin
      cycles = 0;
      aluShamt = 0;
      registerFile[0] = 0;
   end
`endif

endmodule

/*****************************************************************************/
// Notes:
//
// [1] About the "reverse case" statement, also used in Claire Wolf's picorv32:
// It is just a cleaner way of writing a series of cascaded if() statements,
// To understand it, think about the case statement *in general* as follows:
// case (expr)
//       val_1: statement_1
//       val_2: statement_2
//   ... val_n: statement_n
// endcase
// The first statement_i such that expr == val_i is executed.
// Now if expr is 1'b1:
// case (1'b1)
//       cond_1: statement_1
//       cond_2: statement_2
//   ... cond_n: statement_n
// endcase
// It is *exactly the same thing*, the first statement_i such that
// expr == cond_i is executed (that is, such that 1'b1 == cond_i,
// in other words, such that cond_i is true)
// More on this:
//     https://stackoverflow.com/questions/15418636/case-statement-in-verilog
//
// [2] state uses 1-hot encoding (at any time, state has only one bit set to 1).
// It uses a larger number of bits (one bit per state), but often results in
// a both more compact (fewer LUTs) and faster state machine.


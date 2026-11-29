// Vector unit for experiment 05: a minimal RVV 1.0 subset (Zve32x-style,
// integer only, ELEN=32) with VLEN=128, attached to FemtoRV32 Quark.
//
// Organisation, element-serial like the Cray-1:
//
//          Quark (scalar core)
//            │ start, instr, x[rs1]          ▲ done, rd value
//            ▼                               │
//   ┌──────────────────────────────────────────────────────┐
//   │ decode ─► FSM ── i (element index) ──┐               │
//   │                                      ▼               │
//   │   VRF: 32 regs x 128 bit = 128 words of 32 bit       │
//   │   read ports A (vs1), B (vs2), C (vd), S (store)     │
//   │        │A  │B  │C                                    │
//   │        ▼   ▼   ▼                                     │
//   │      [ add | mul | macc | mv | ext ] ─► write port   │
//   │      [ reduction accumulator acc ]                   │
//   │   load/store engine ◄──► memory bus (when Quark lets go)
//   └──────────────────────────────────────────────────────┘
//
// One element per clock through the ALU, whatever the SEW. Loads and
// stores move one 32-bit word per 2 cycles when the address is word
// aligned, otherwise one byte per 2 cycles.
//
// Register layout follows the spec: element i of a register group with
// EEW bytes per element sits at byte i*EEW of the group, and a group of
// LMUL registers is LMUL consecutive registers. So with 4 words per
// register, byte b of group vN is in VRF word 4*N + b/4.
//
// Supported (unmasked only, vm=1):
//   vsetvli, vsetivli           SEW e8/e16/e32, LMUL m1/m2/m4/m8
//   vle8/16/32.v, vse8/16/32.v  unit stride
//   vadd.vv/vx/vi  vmul.vv/vx  vmacc.vv/vx
//   vwmul.vv/vx  vwmacc.vv/vx   (2*SEW result)
//   vsext.vf2/vf4  vzext.vf2/vf4
//   vredsum.vs  vwredsum.vs
//   vmv.v.v/v.x/v.i  vmv.s.x  vmv.x.s
// Anything else (and vsetvl, masked ops, fractional LMUL, SEW=64) sets
// the sticky 'illegal' output and does nothing. Tails are always left
// undisturbed, which is legal for both tu and ta.
//
// Simplifications against the spec: no vstart (instructions are not
// interruptible), no vector CSRs readable by csrr, and no checks of
// register-group alignment or overlap.
//
// [exp08] Copied unchanged from experiment 05 except for the new 'idle'
// output: the pipeline needs it to know when it may start an instruction
// and when the vector unit owns the data port.

module vu (
    input             clk,
    input             reset_n,

    input             start,      // one-cycle pulse from Quark's EXECUTE
    input      [31:0] instr,
    input      [31:0] xs1_in,     // x[rs1]
    output            done,       // one-cycle pulse: instruction finished
    output reg        xwe,        // with done: write xdata to rd
    output reg [31:0] xdata,
    output reg        illegal,    // sticky
    output            idle,       // [exp08] ready for a new instruction

    output     [31:0] mem_addr,
    output     [31:0] mem_wdata,
    output     [3:0]  mem_wmask,
    output            mem_rstrb,
    input      [31:0] mem_rdata,
    input             mem_rbusy,
    input             mem_wbusy
);

    // ------------------------------------------------------------------
    // Architectural state: vl and vtype (vsew, vlmul, vill), and the VRF.
    // ------------------------------------------------------------------
    reg  [7:0] vl;         // up to 128 (e8, m8)
    reg  [1:0] vsew;       // 0: e8, 1: e16, 2: e32
    /* verilator lint_off UNUSED */ // kept as architectural state; only vl depends on it
    reg  [1:0] vlmul;      // 0: m1 .. 3: m8
    /* verilator lint_on UNUSED */
    reg        vill;

    reg  [31:0] vrf [0:127];

    // ------------------------------------------------------------------
    // The instruction being executed, latched at start.
    // ------------------------------------------------------------------
    reg  [31:0] ir;
    reg  [31:0] xs1;

    wire [6:0] opc  = ir[6:0];
    wire [2:0] f3   = ir[14:12];
    wire [5:0] f6   = ir[31:26];
    wire       vm   = ir[25];
    wire [4:0] rs2f = ir[24:20];   // vs2
    wire [4:0] rs1f = ir[19:15];   // vs1 / rs1 / simm5 / uimm5
    wire [4:0] rdf  = ir[11:7];    // vd / vs3 / rd

    wire isOPV = (opc == 7'b1010111);
    wire isVLD = (opc == 7'b0000111);
    wire isVST = (opc == 7'b0100111);

    // OP-V funct3 categories
    wire fIVV = isOPV & (f3 == 3'b000);
    wire fMVV = isOPV & (f3 == 3'b010);
    wire fIVI = isOPV & (f3 == 3'b011);
    wire fIVX = isOPV & (f3 == 3'b100);
    wire fMVX = isOPV & (f3 == 3'b110);
    wire fCFG = isOPV & (f3 == 3'b111);

    wire srcVX = fIVX | fMVX;      // operand A from x[rs1]
    wire srcVI = fIVI;             // operand A from simm5

    wire opADD   = (f6 == 6'b000000) & (fIVV | fIVX | fIVI);
    wire opMV    = (f6 == 6'b010111) & (fIVV | fIVX | fIVI) & (rs2f == 5'd0);
    wire opMUL   = (f6 == 6'b100101) & (fMVV | fMVX);
    wire opMACC  = (f6 == 6'b101101) & (fMVV | fMVX);
    wire opWMUL  = (f6 == 6'b111011) & (fMVV | fMVX);
    wire opWMACC = (f6 == 6'b111101) & (fMVV | fMVX);
    wire opRED   = (f6 == 6'b000000) & fMVV;                      // vredsum.vs
    wire opWRED  = (f6 == 6'b110001) & fIVV;                      // vwredsum.vs
    wire opXS    = (f6 == 6'b010000) & fMVV & (rs1f == 5'd0);     // vmv.x.s
    wire opSX    = (f6 == 6'b010000) & fMVX & (rs2f == 5'd0);     // vmv.s.x
    // VXUNARY0: vs1 field 00100 zext.vf4, 00101 sext.vf4, 00110 zext.vf2, 00111 sext.vf2
    wire opEXT   = (f6 == 6'b010010) & fMVV & (rs1f[4:2] == 3'b001);
    wire extVF4  = ~rs1f[1];
    wire extSGN  =  rs1f[0];

    wire wide    = opWMUL | opWMACC | opWRED;
    wire isRED   = opRED | opWRED;
    wire isELEM  = opADD | opMV | opMUL | opMACC | opWMUL | opWMACC | opEXT;

    // element widths, as log2(bytes)
    wire [1:0] eewD = vsew + {1'b0, wide};                        // destination
    wire [1:0] eewB = opEXT ? vsew - (extVF4 ? 2'd2 : 2'd1) : vsew; // vs2
    wire [1:0] eewA = isRED ? eewD : vsew;                        // vs1

    // unit-stride loads/stores: nf=0, mew=0, mop=00, lumop/sumop=0, vm=1
    wire [1:0] eewM = (f3 == 3'b000) ? 2'd0 : (f3 == 3'b101) ? 2'd1 : 2'd2;
    wire memOK = (ir[31:26] == 6'b000000) & vm & (rs2f == 5'd0) &
                 (f3 == 3'b000 | f3 == 3'b101 | f3 == 3'b110);

    wire cfgOK  = fCFG & (~ir[31] | (ir[31:30] == 2'b11));        // vsetvli / vsetivli
    wire known  = cfgOK | (isVLD | isVST) & memOK |
                  vm & (isELEM | isRED | opXS | opSX);
    wire badSEW = wide & (vsew == 2'd2) |                          // would need e64
                  opEXT & (extVF4 ? (vsew != 2'd2) : (vsew == 2'd0));
    wire isIllegal = ~known | ~cfgOK & (vill | badSEW);

    // ------------------------------------------------------------------
    // vsetvli / vsetivli: new vtype and vl.
    // ------------------------------------------------------------------
    /* verilator lint_off UNUSED */ // zimm[7:6] = vma, vta: tails are always undisturbed
    wire [10:0] zimm   = ir[31] ? {1'b0, ir[29:20]} : ir[30:20];
    /* verilator lint_on UNUSED */
    wire [2:0]  nsew   = zimm[5:3];
    wire [2:0]  nlmul  = zimm[2:0];
    wire        nOK    = (nsew <= 3'd2) & (nlmul <= 3'd3) & (zimm[10:8] == 3'd0);
    wire [7:0]  vlmax  = (8'd16 >> nsew[1:0]) << nlmul[1:0];
    wire [31:0] avl    = ir[31]          ? {27'd0, rs1f} :         // vsetivli uimm5
                         (rs1f != 5'd0)  ? xs1 :
                         (rdf  != 5'd0)  ? 32'hffffffff :          // rs1=x0: VLMAX
                                           {24'd0, vl};            // keep vl
    wire [7:0]  nvl    = ~nOK ? 8'd0 : (avl > {24'd0, vlmax}) ? vlmax : avl[7:0];

    // ------------------------------------------------------------------
    // VRF read ports. elem(): pull an EEW-wide element out of a word and
    // sign- or zero-extend it to 32 bits.
    // ------------------------------------------------------------------
    function [31:0] elem(input [31:0] w, input [1:0] boff, input [1:0] eew, input sgn);
        reg [31:0] s;
        begin
            s = w >> {boff, 3'b000};
            case (eew)
                2'd0:    elem = {{24{sgn & s[7]}},  s[7:0]};
                2'd1:    elem = {{16{sgn & s[15]}}, s[15:0]};
                default: elem = s;
            endcase
        end
    endfunction

    reg  [7:0] i;                                  // element index

    // byte offset of element i inside its register group (max 127 << 2)
    wire [8:0] boffA = (isRED ? 9'd0 : {1'b0, i}) << eewA;
    wire [8:0] boffB = (opXS  ? 9'd0 : {1'b0, i}) << eewB;
    wire [8:0] boffC = {1'b0, i} << eewD;
    wire [6:0] widxA = {rs1f, 2'b00} + boffA[8:2];
    wire [6:0] widxB = {rs2f, 2'b00} + boffB[8:2];
    wire [6:0] widxC = {rdf,  2'b00} + boffC[8:2];

    wire [31:0] vA = elem(vrf[widxA], boffA[1:0], eewA, 1'b1);
    wire [31:0] vB = elem(vrf[widxB], boffB[1:0], eewB, ~opEXT | extSGN);
    wire [31:0] vC = elem(vrf[widxC], boffC[1:0], eewD, 1'b1);

    // .vx: the scalar is truncated to SEW, then sign-extended (spec 10.1)
    wire [31:0] opA = srcVX ? elem(xs1, 2'd0, vsew, 1'b1) :
                      srcVI ? {{27{rs1f[4]}}, rs1f} : vA;

    // ------------------------------------------------------------------
    // The element ALU: one multiplier, one adder.
    // ------------------------------------------------------------------
    wire [31:0] prod = opA * vB;                   // low 32 bits, signed or not
    wire [31:0] res  = opADD          ? opA + vB :
                       opMV           ? opA :
                       opEXT          ? vB :
                       (opMACC | opWMACC) ? vC + prod :
                                        prod;      // vmul, vwmul

    reg  [31:0] acc;                               // reduction accumulator

    // ------------------------------------------------------------------
    // Control.
    // ------------------------------------------------------------------
    localparam S_IDLE = 3'd0, S_DECODE = 3'd1, S_LDREQ = 3'd2, S_LDDATA = 3'd3,
               S_ST   = 3'd4, S_ALU    = 3'd5, S_REDWR = 3'd6, S_DONE   = 3'd7;
    reg  [2:0] st;

    // load/store engine: memory byte address p, VRF byte index j
    reg  [31:0] p;
    reg  [8:0]  j;
    reg  [8:0]  total;                             // vl * EEW bytes
    reg         wmode;                             // word-aligned: 4 bytes per transfer
    wire [8:0]  left   = total - j;
    wire [3:0]  wmaskN = (left >= 9'd4) ? 4'b1111 : (4'b1111 >> (3'd4 - left[2:0]));
    wire [6:0]  widxJ  = {rdf, 2'b00} + j[8:2];
    wire [31:0] sword  = vrf[widxJ];               // port S: store data
    wire [8:0]  jstep  = wmode ? 9'd4 : 9'd1;

    assign mem_addr  = {p[31:2], 2'b00};
    assign mem_rstrb = (st == S_LDREQ) & ~mem_wbusy;
    assign mem_wmask = (st == S_ST) & ~mem_wbusy ?
                       (wmode ? wmaskN : 4'b0001 << p[1:0]) : 4'b0000;
    // byte mode: VRF byte j[1:0] of sword goes to memory lane p[1:0]
    /* verilator lint_off UNUSED */
    wire [31:0] swShift = sword >> {j[1:0], 3'b000};
    /* verilator lint_on UNUSED */
    wire [7:0]  sByte   = swShift[7:0];
    assign mem_wdata = wmode ? sword : {24'd0, sByte} << {p[1:0], 3'b000};

    assign done = (st == S_DONE) & ~mem_wbusy;
    assign idle = (st == S_IDLE);                  // [exp08]

    // ------------------------------------------------------------------
    // VRF write port: an element (ALU, reduction result, vmv.s.x) or a
    // load word.
    // ------------------------------------------------------------------
    wire        weElem = (st == S_ALU) & ~isRED |
                         (st == S_REDWR) |
                         (st == S_DECODE) & opSX & ~isIllegal & (vl != 8'd0);
    wire [7:0]  eidx   = (st == S_ALU) ? i : 8'd0;
    wire [31:0] evalue = (st == S_ALU) ? res : (st == S_REDWR) ? acc : xs1;
    wire [8:0]  boffW  = {1'b0, eidx} << eewD;
    wire [3:0]  ebase  = (eewD == 2'd0) ? 4'b0001 : (eewD == 2'd1) ? 4'b0011 : 4'b1111;

    wire        weLoad = (st == S_LDDATA) & ~mem_rbusy;

    wire [6:0]  wIdx  = weLoad ? widxJ : {rdf, 2'b00} + boffW[8:2];
    wire [3:0]  wBE   = weLoad ? (wmode ? wmaskN : 4'b0001 << j[1:0]) :
                                 ebase << boffW[1:0];
    // byte mode: memory lane p[1:0] goes to VRF byte j[1:0]
    /* verilator lint_off UNUSED */
    wire [31:0] lwShift = mem_rdata >> {p[1:0], 3'b000};
    /* verilator lint_on UNUSED */
    wire [7:0]  lByte   = lwShift[7:0];
    wire [31:0] wData = weLoad ? (wmode ? mem_rdata : {24'd0, lByte} << {j[1:0], 3'b000}) :
                                 evalue << {boffW[1:0], 3'b000};

    always @(posedge clk) begin
        if (weElem | weLoad) begin
            if (wBE[0]) vrf[wIdx][ 7: 0] <= wData[ 7: 0];
            if (wBE[1]) vrf[wIdx][15: 8] <= wData[15: 8];
            if (wBE[2]) vrf[wIdx][23:16] <= wData[23:16];
            if (wBE[3]) vrf[wIdx][31:24] <= wData[31:24];
        end
    end

    // ------------------------------------------------------------------
    // The FSM.
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (!reset_n) begin
            st <= S_IDLE; vl <= 8'd0; vsew <= 2'd0; vlmul <= 2'd0; vill <= 1'b1;
            illegal <= 1'b0; xwe <= 1'b0;
        end else case (st)

        S_IDLE: if (start) begin
            ir  <= instr;
            xs1 <= xs1_in;
            xwe <= 1'b0;
            st  <= S_DECODE;
        end

        S_DECODE: begin
            i <= 8'd0;
            if (isIllegal) begin
                illegal <= 1'b1;
                st <= S_DONE;
            end else if (fCFG) begin
                vl <= nvl; vsew <= nsew[1:0]; vlmul <= nlmul[1:0]; vill <= ~nOK;
                xdata <= {24'd0, nvl}; xwe <= 1'b1;
                st <= S_DONE;
            end else if (opXS) begin
                xdata <= vB; xwe <= 1'b1;   // vs2[0], sign-extended from SEW
                st <= S_DONE;
            end else if (opSX) begin
                st <= S_DONE;               // the write happens in this cycle
            end else if (isVLD | isVST) begin
                p     <= xs1;
                j     <= 9'd0;
                total <= {1'b0, vl} << eewM;
                wmode <= (xs1[1:0] == 2'b00);
                st    <= (vl == 8'd0) ? S_DONE : isVLD ? S_LDREQ : S_ST;
            end else begin                  // element-wise or reduction
                st <= (vl == 8'd0) ? S_DONE : S_ALU;
            end
        end

        S_LDREQ: if (~mem_wbusy) st <= S_LDDATA;

        S_LDDATA: if (~mem_rbusy) begin
            p <= wmode ? p + 32'd4 : p + 32'd1;
            j <= j + jstep;
            st <= (j + jstep >= total) ? S_DONE : S_LDREQ;
        end

        S_ST: if (~mem_wbusy) begin
            p <= wmode ? p + 32'd4 : p + 32'd1;
            j <= j + jstep;
            if (j + jstep >= total) st <= S_DONE;
        end

        S_ALU: begin
            if (isRED) acc <= ((i == 8'd0) ? vA : acc) + vB;
            if (i == vl - 8'd1) st <= isRED ? S_REDWR : S_DONE;
            else                i  <= i + 8'd1;
        end

        S_REDWR: st <= S_DONE;

        S_DONE: if (~mem_wbusy) st <= S_IDLE;

        endcase
    end

`ifdef BENCH
    integer k;
    initial for (k = 0; k < 128; k = k + 1) vrf[k] = 32'd0;
`endif

endmodule

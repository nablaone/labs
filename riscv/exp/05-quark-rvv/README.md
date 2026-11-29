# 05-quark-rvv: 04 + a minimal RVV vector unit (VLEN=128, element-serial)

Derived from: 04-quark-mac (Quark + Zmmul + mac). New file rtl/vu.v.
Changes in rtl/femtorv32_quark.v are marked [exp05].

What it is: a subset of the standard RISC-V vector extension (RVV 1.0),
integer only with ELEN=32, in the spirit of Zve32x. It uses the real
encodings, so the stock assembler builds the code
(-march=rv32i_zmmul_zicsr_zve32x) and QEMU (-cpu
rv32,v=true,vlen=128) runs the same binaries as the golden reference.

Supported, unmasked only:
vsetvli and vsetivli, with SEW e8/e16/e32 and LMUL m1/m2/m4/m8
vle8/16/32.v and vse8/16/32.v, unit stride, any alignment
vadd.vv/vx/vi, vmul.vv/vx, vmacc.vv/vx
vwmul.vv/vx and vwmacc.vv/vx, which produce 2*SEW results
vsext.vf2/vf4 and vzext.vf2/vf4
vredsum.vs and vwredsum.vs
vmv.v.v/v.x/v.i, vmv.s.x, vmv.x.s
Anything else, including masked ops, vsetvl, fractional LMUL and SEW=64,
raises the core's new illegal pin. The testbench then stops with
"[tb] ILLEGAL". Tails are always left undisturbed (legal for both tu and
ta). There's no vstart and there are no readable vector CSRs.

Hardware (vu.v):
The VRF has 32 registers x 128 bits, stored as 128 words of 32 bits.
Element i of a group with EEW bytes per element is at byte i*EEW of the
group, which is the spec's layout. A group of LMUL registers is just
consecutive words.
It is element-serial: one element per clock through one multiplier and
one adder, whatever the SEW (the Cray-1 approach). Read ports A (vs1),
B (vs2) and C (vd, for macc), one write port.
Reductions run through an accumulator register and write vd[0] at the
end.
Load/store engine: when the address is word aligned, it moves a whole
32-bit word per 2 cycles; otherwise one byte per 2 cycles.
.vx scalars are truncated to SEW and then sign-extended, as the spec
requires.

Quark integration: OP-V, LOAD-FP and STORE-FP go to the vector unit in
EXECUTE. Quark waits in a new state, VEC_WAIT, and the vector unit owns
the memory bus while it does. On done, Quark writes rd if asked
(vsetvli, vmv.x.s). The fixed cost is about 5-6 cycles per vector
instruction (fetch, wait, execute, decode, done).

Software:
sw/vtest has 233 checks of every op against plain C, including
unaligned loads/stores, LMUL=2 groups, tails, vl=0, and the truncation
of .vx scalars. It passes on QEMU and in simulation.
sw/dot8_rvv (dot_rvv.S) strip-mines 64 elements at a time: vle8 x2,
vwmul.vv (int8 x int8 -> int16), then vwredsum.vs into a running int32.
sw/dot8_vmacc (dot_vmacc.S) is the "vector MAC": 32 int32 partial sums
in v8..v15, with vsext.vf4 x2 + vmacc.vv per strip and one vredsum at
the end. It needs tu (tail undisturbed): with ta the last, shorter
strip could clobber the partial sums above vl.

Mutation check: five injected bugs (no sign-extension of vs2, the wrong
byte lane in unaligned loads, .vx not truncated, one element past vl,
vsetvli rs1=x0 not giving VLMAX). vtest catches all five. The .vx one
was missed at first, which exposed a gap in the test, now closed.

Results (make run E=05), cycles per MAC:
dot256: 01 RV32I 418, 03 mul 26.1, 04 mac 23.1, dot8_rvv 3.88 (993
cycles), dot8_vmacc 5.81 (1488 cycles).
dense16x64: 01 419, 03 26.6, 04 23.6, dot8_rvv 4.68 (4790), dot8_vmacc
7.49 (7670).
So the RVV widening kernel is 6.0x faster than mac and 108x faster than
pure RV32I on dot256. dense is a bit slower per MAC, because every
64-element row pays the call, setup and final reduction.

Where the 3.9 cycles go (dot_rvv, per element): loads 2 x 0.5 (one word
per 2 cycles), vwmul 1, vwredsum 1, which gives about 3. The rest is
about 6 cycles per vector instruction, spread over 64 elements.
vmacc is slower than the widening kernel because it does three
element-serial passes per element (2 x vsext and vmacc, at e32) and its
strips are only 32 long.

Ways to go faster from here: process 4 x e8 lanes per clock (the
datapath is already 32 bits wide), pipelined loads (one word per cycle),
and chaining (start vwmul while the loads are still streaming).

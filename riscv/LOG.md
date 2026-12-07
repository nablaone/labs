# riscv lab log

## 2026-11-25 — start, picking a reference core

Goal of the lab: learn RISC-V by reading and building a core in Verilog,
move it to an FPGA later, then add custom opcodes for neural inference.

State: empty directory. No HDL tools installed yet (iverilog, verilator,
yosys and a RISC-V GCC all missing).

Candidate cores looked at (GitHub stars and licence as of today):

FemtoRV32 Quark, from BrunoLevy/learn-fpga (3.8k stars, BSD-3-Clause).
https://github.com/BrunoLevy/learn-fpga
File: FemtoRV/RTL/PROCESSOR/femtorv32_quark.v, 420 lines, RV32I, one file.
The repo also has the "From Blinker to RISC-V" tutorial
(FemtoRV/TUTORIALS/FROM_BLINKER_TO_RISCV), which builds a core step by
step. Simplest thing to read end to end. Chosen as the first core.

PicoRV32, from YosysHQ/picorv32 (4.4k stars, ISC).
https://github.com/YosysHQ/picorv32
File: picorv32.v, about 95 KB, RV32IMC, heavily configurable, battle-tested.
Has the PCPI (Pico Co-Processor Interface): undecoded instructions are
handed to an external module, which is exactly the hook needed for custom
neural-inference opcodes. Likely the base for step 4.

SERV, from olofk/serv (1.9k stars, ISC).
https://github.com/olofk/serv
Bit-serial RV32I, the smallest core around, split over about 18 files.
Interesting for area, slow, and harder to follow as a first core.

DarkRISCV, from darklife/darkriscv (2.6k stars, BSD-3-Clause).
https://github.com/darklife/darkriscv
Small pipelined RV32I/E, lots of FPGA board ports. Possible reference
when picking a board.

Decision: read and simulate FemtoRV32 Quark first, keep PicoRV32 in mind
for the custom-opcode phase.

Next: install icarus-verilog, verilator, gtkwave, yosys and a RISC-V GCC;
vendor femtorv32_quark.v; write a minimal testbench with a ROM running a
few instructions and look at the waveforms.

## 2026-11-25 — [01] Docker toolchain, hello on QEMU and on FemtoRV32 Quark

Core: FemtoRV32 Quark, vendored unchanged into vendor/femtorv32/ from
BrunoLevy/learn-fpga commit f5ada24ae6cca67d99889daec2c4ee44a6e59417,
file FemtoRV/RTL/PROCESSOR/femtorv32_quark.v plus the repo LICENSE
(BSD-3-Clause).

Toolchain: Docker image riscv-lab, built from docker/Dockerfile on
ubuntu:24.04 (arm64 host), 1.01 GB. Versions inside:
Icarus Verilog 12.0
Verilator 5.020
riscv64-unknown-elf-gcc 13.2.0 (Ubuntu package, used with
-march=rv32i -mabi=ilp32; its multilib libgcc for rv32i links fine)
QEMU 8.2.2, qemu-system-riscv32

Memory map, the same for QEMU virt and the testbench:
RAM 0x80000000, 64 KB (QEMU loads -kernel there when -bios none)
UART THR 0x10000000 (write a byte, it gets printed)
exit device 0x00100000 (sifive_test: 0x5555 means pass,
(code<<16)|0x3333 means fail)

Gotcha: Quark's default ADDR_WIDTH is 24, which would alias 0x10000000
to 0x0 and 0x80000000 to 0x0. The testbench sets ADDR_WIDTH=32 and
RESET_ADDR=0x80000000.

Program: sw/hello, made of crt0.S (stack, zero .bss, call main, report
the exit code) and hello.c (prints through the UART, times one puts with
rdcycle). It's 329 bytes of text.

Testbench: sim/tb_femto.v, synchronous RAM loaded with $readmemh from
build/hello.hex (made with objcopy -O binary, then od -tx4, one
little-endian word per line). make sim SIMARGS=+vcd dumps build/tb.vcd.

Results:
make qemu prints "hello from rv32i", with rdcycle 0x15261 for the line.
That number is meaningless, because QEMU TCG doesn't model cycles.
make sim prints "hello from rv32i", with rdcycle 0x13a = 314 cycles for
17 characters, and the whole program PASSes in 1190 cycles. Quark takes
3 to 4 cycles per instruction (fetch, wait, execute, plus a wait state
for loads, stores and shifts), and shifts cost 1 cycle per bit.
make lint shows only one Verilator warning, DECLFILENAME (the file name
differs from the module name).

Gotcha: host make thought sw and sim were up to date because
directories with those names exist. Fixed by marking them .PHONY on the
host side of the Makefile.

Next: look at the waveform (make sim with +vcd, GTKWave on the host),
walk through one instruction per state of the Quark FSM, then write a
small benchmark (int8 dot product) as the baseline for custom opcodes.

## 2026-11-25 — restructure: numbered experiments and a common bench

Why: there will be many CPU variants, and every one should stay readable
and runnable side by side.

New layout. exp/NN-name/ holds one experiment: its own copy of the CPU in
rtl/, a thin testbench in sim/tb.v, its own programs in sw/, exp.mk and
README.md. common/ holds what all experiments share: sim/soc.v (clock,
reset, RAM, UART probe, exit device), sw/rt/ (crt0.S, link.ld, lib.h
with putc_/puts_/puthex/rdcycle), the shared programs (sw/hello) and the
make rules (mk/rules.mk).

The first experiment is exp/01-femto-quark, a copy of
vendor/femtorv32/femtorv32_quark.v, unchanged.

Make: make list, make run E=01 [P=hello] [SIMARGS=+vcd], make lint E=01,
make qemu P=hello, make compare (one line per experiment and program),
make new E=NN FROM=MM NAME=x.

Changes in the bench along the way:
The hex image is now padded to the full 64 KB (objcopy --pad-to), so
$readmemh no longer warns about a short file.
The bench takes +maxcycles=<n>, default 1000000.
The linker warning about an RWX segment is silenced, since one flat RAM
region is intended.

Gotcha, a reset race in the testbench. After the move, hello reported
1189 cycles instead of 1190, with a byte-identical binary. The bench
released reset with a blocking "reset_n = 1" right after
@(posedge clk). Whether the CPU sees the new value on that same edge
depends on the order the simulator happens to run things in, and adding
a port hop (reset now comes out of soc.v) flipped it. Fixed with a
non-blocking "reset_n <= 1", which always changes after the edge, the
way a real flip-flop output does. Result: back to 1190 cycles, now
deterministic. Lesson: in a testbench, drive anything the DUT samples on
a clock edge with <=, or away from the edge.

Results:
make compare prints "01-femto-quark hello PASS 1190 cycles".
make qemu P=hello still prints hello.
make new E=99 FROM=01 NAME=scratch was tested and the scratch copy then
deleted.

Next: unchanged from the previous entry (waveform walk-through, then an
int8 dot-product benchmark in common/sw/ as the baseline).

## 2026-11-25 — [02] custom opcodes: puts rs1 and abort

Goal: see how far the simple core has to change to take new
instructions. Started with make new E=02 FROM=01 NAME=quark-ops.

Encoding: the custom-0 major opcode, 0x0B, which the RISC-V spec
reserves for exactly this. R-type layout, with funct3 selecting the
operation:
puts rs1 is funct3=000, so puts a0 = 0x0005000b
abort is funct3=001, giving 0x0000100b
The assembler doesn't know them. .insn r 0x0B, f3, 0, rd, rs1, rs2
encodes them, and GNU as macros in exp/02-quark-ops/sw/hello_ops/ops.h
make "puts a0" and "abort" read like real mnemonics.

What it took in the core. It's 96 added or changed lines, every one
marked [exp02].
A decoder fix. Quark decodes JAL from instr[3] alone, an area trick that
holds only while JAL is the only opcode with bit 3 set. All four custom
opcodes (0x0B, 0x2B, 0x5B, 0x7B) have bit 3 set, so puts would have run
as a jump. Replaced it with a full opcode compare. Lesson: minimal cores
cut decode corners, so check what an unused opcode actually does before
claiming it.
Three new one-hot states: PUTS_RD, PUTS_WR and HALT.
New datapath for puts: a pointer register, a byte selector on
mem_rdata, two new inputs on the address mux (pointer, PUTS_ADDR), and a
mux on write-data lane 0.
Write-back disabled for custom ops, and a new output pin, halted.
The bus handshakes are respected (PUTS_RD waits for !mem_wbusy), so a
real, slow UART would still work.

Results:
In hello_ops, the 17-character line takes 311 cycles with the software
puts_ and 43 with the hardware puts, 7.2x faster. That's 2 cycles per
character, against roughly 5 instructions x 3-4 cycles in software.
hello_ops ends with ABORT at pc 0x8000011c after 1292 cycles.
Plain hello on 02 is 1177 cycles, identical to 01.
make lint E=02 is clean, after marking the unused upper bits of the
byte selector with lint_off.

Bug found on the way, in common: an unaligned .bss. In hello_ops the
"\n" of the string disappeared in both the software and hardware print,
which pointed away from the new hardware. Cause: __bss_start was
0x80000192. crt0 clears .bss with sw, and Quark ignores the low address
bits of sw, so it zeroed the word at 0x80000190, the last bytes of
.rodata. Fixed with ALIGN(4) before __bss_start in common/sw/rt/link.ld.

Result change caused by the fix: 01 hello went from 1190 to 1177 cycles.
hello has no .bss, but with an unaligned start the clear loop still ran
once and overwrote a harmless 0 byte. Now the loop is skipped, saving
13 cycles. The 01 README is updated.

make compare now also reports ABORT:
01-femto-quark hello PASS 1177 cycles
02-quark-ops hello PASS 1177 cycles
02-quark-ops hello_ops ABORT 1292 cycles

Ideas this opens up: puts is a tiny DMA engine, a multi-cycle instruction
that owns the bus. A MAC or dot-product instruction can use the same
pattern, streaming two int8 vectors from RAM while the FSM loops.

## 2026-11-25 — [03] Zmmul, and the int8 benchmark

Goal: a hardware multiplier, through the standard Zmmul extension (the
multiply half of M), as the fair baseline for later custom MAC/dot
opcodes.

New common programs:
common/sw/multest checks mul, mulh, mulhsu and mulhu on 17 operand pairs
(68 checks), with edge cases such as 0x80000000 squared, -1 x -1, and
signed x unsigned mixes. The expected values are generated by Python on
the host (exact integers) into vectors.h. The ops are written as inline
asm with ".option arch, +zmmul", so the program also builds for rv32i.
It passes on QEMU.
common/sw/dot8 is an int8 benchmark in plain C: dot256 (256 MACs) and
dense16x64 (1024 MACs), with data from xorshift32 so that generating it
needs no multiply. The expected results are 0xffff73a1 and 0x1f8e0286;
QEMU and an independent Python model of the same generator and kernels
agree. The first constants in the file were placeholders, and QEMU
flagged them WRONG, as it should.
dot8 was added to 01's program list as the pure-RV32I baseline.
The bench's default maxcycles went from 1M to 20M, because dot8 on 01
takes 772k cycles. Simulating it takes about 8 seconds.

Core (exp/03-quark-zmmul):
Decode: isMULDIV = isALUreg & instr[25] (funct7=0000001).
A combinational 33x33 signed multiplier, with operands extended by
funct3. mul takes bits 31:0 of the product, mulh* take bits 63:32. No
extra cycle.
Gotcha: mulh and divu share their funct3 with SLL and SRL/SRA, so they
would have started the serial shifter. Gated with ~isMULDIV.
div/rem write 0, since they aren't in Zmmul and Quark has no trap.
Firmware is built with -march=rv32i_zmmul, and the C code is unchanged.

Results:
multest on 03 passes 68/68. On 01 it fails 57/68 (Quark ignores funct7
and runs mul as add), so the test does discriminate.
dot256 takes 106936 cycles on 01 (418/MAC) and 6686 on 03 (26.1/MAC),
16.0x faster.
dense16x64 takes 429542 cycles on 01 (419/MAC) and 27286 on 03
(26.6/MAC), 15.7x faster.
The whole dot8 program takes 771829 cycles on 01 and 269323 on 03. On 03
most of the time is now spent generating the data: xorshift's shifts by
13, 17 and 5 go through Quark's serial shifter at 1 cycle per bit. Read
the per-kernel rdcycle numbers, not the PASS total.
hello takes 1177 cycles on every experiment, unchanged.

Anatomy of 26 cycles per MAC. The compiler's inner loop is add, add, lb,
lb, addi, mul, add, bne, 8 instructions per MAC. 2 loads x 4 cycles plus
6 x 3 cycles = 26, which matches exactly. The multiply is 1 of the 8,
and the rest is addressing, loads and loop control. That is the case for
dot4: one lw brings 4 int8 values, so the same loop handles 4 MACs per
pass. Estimate: lw, lw, dot4, addi, addi, bne, about 20 cycles per 4
MACs, around 5 per MAC.

Next: exp 04, a custom dot4 (int8 x 4, accumulate into rd, the smaqa /
pv.sdotsp.b semantics) on top of 03, measured against 03.

## 2026-11-26 — [04] mac rd, rs1, rs2

Before building, we discussed operand count: R4 (4 operands, as in
fmadd), accumulate into rd, a fixed accumulator register such as t0, and
vector-style implicit state. The key point: rd += a*b also needs three
register reads, the same as R4. Only a hidden accumulator outside the
register file avoids the third read. A fixed GPR only pays off if it is
pulled out of the register-file RAM (and then it could be wider, like a
40-bit DSP accumulator with guard bits). Don't use t0 specifically: x5
is the alternate link register (millicode, -msave-restore). We chose
the RISC-V convention, an explicit rd, which allows several
accumulators. A DSP-style dedicated accumulator stays a candidate for
comparison.

Built exp/04-quark-mac from 03 (so Zmmul stays).
mac rd, rs1, rs2 is custom-0, R-type, funct3=000:
rd = rd + rs1*rs2.
Third read port: rdVal <= registerFile[mem_rdata[11:7]] in WAIT_INSTR.
The product comes from the 03 multiplier, plus a new 32-bit adder. Still
3 cycles.
The JAL decode shortcut is fixed again, since 03 came from 01 and not
from 02.

Common changes:
dot8.c gets a DOT8_CUSTOM_KERNEL hook. An experiment program defines
dot() and includes "dot8/dot8.c", so the data and checks stay
byte-identical.
The include path gets -Icommon/sw, so programs can include other
programs' headers (mactest reuses multest/vectors.h).
make compare afterwards: every earlier number is unchanged (01 dot8
771829, 03 dot8 269323, hello 1177 everywhere).

Tests: mactest has 22 checks with mul+add as the reference, covering
wrap-around, aliasing of rd with rs1/rs2, and mac x0. Mutation check:
with rdVal forced to 0, 21 of 22 fail, so the aliasing tests do exercise
the third read port. Restored, all pass.

Results:
dot256: 6686 cycles (26.1/MAC) with mul+add, 5918 (23.1/MAC) with mac,
1.13x.
dense16x64: 27286 (26.6/MAC) against 24214 (23.6/MAC), 1.13x.
The loop is add, add, addi, lb, lb, mac, bne: 7 instructions,
2x4 + 5x3 = 23 cycles, which matches exactly.

Lesson: on a multi-cycle core with no pipelining, an instruction that
merges two ops saves one instruction slot (3 cycles) and nothing more.
mac pays off only when the loop around it is short. Here the loop body
is mostly overhead (pointer adds, byte loads, counter, branch), so the
next step has to cut work per MAC, not per instruction: dot4 (one lw
brings 4 int8 values, 4 MACs per instruction), then a streaming dot.

Next: exp 05, dot4 rd, rs1, rs2 (rd += sum of 4 x s8*s8), from 04.

## 2026-11-26 — [05] RVV vector unit (VLEN=128, element-serial)

Goal: a vectorized MAC through the standard vector extension, not a
custom op.

Toolchain check: binutils 2.42 assembles RVV for -march=..._zve32x, and
GCC 13 has the intrinsics but doesn't auto-vectorize (that comes with
GCC 14). Zvqdotq (the int8 4-way vector dot) is unknown to this
binutils. QEMU 8.2 runs RVV with -cpu rv32,v=true,vlen=128,elen=32 (there
is no zve32x property). It traps until mstatus.VS is set, so programs
run "li t0,0x200; csrs mstatus,t0". On Quark that is a SYSTEM
instruction with rd=x0, so it is harmless.

Order of work: software first, verified on QEMU, then the RTL.
vtest checks every op against plain C. The kernels are dot_rvv.S
(vwmul + vwredsum, e8 m4) and dot_vmacc.S (vsext.vf4 + vmacc.vv into 32
int32 partial sums, e32 m8, one vredsum at the end).
QEMU: vtest 217/217, and both kernels give the expected dot8 results.

Hardware: exp/05-quark-rvv/rtl/vu.v, about 330 lines. VRF of 128 x
32-bit words, one element per clock, one multiplier and one adder, a
reduction accumulator, and a load/store engine that moves words when
aligned and bytes otherwise. Integrated into Quark through a new state,
VEC_WAIT; the vector unit is bus master while Quark waits. A new illegal
pin and a tb watcher, plus ILLEGAL in make compare.
It passed vtest on the first simulation run, which is why it then got a
mutation test. Five injected bugs; four were caught. The missed one,
.vx scalars not truncated to SEW, was a test gap (every .vx test used
small scalars). Added vwmul.vx with x=300 at e8 (must act as 44). QEMU
agrees, the mutant fails, and vtest now has 233 checks, all passing.

Common changes:
make qemu E=NN P=prog runs the experiment's build on EXP_QEMU_CPU.
make compare reports ILLEGAL.
make compare afterwards: all earlier numbers unchanged.

Results, cycles per MAC:
dot256: RV32I 418, mul 26.1, mac 23.1, rvv widening 3.88, rvv vmacc
5.81.
dense16x64: 419, 26.6, 23.6, 4.68, 7.49.
The RVV widening kernel is 6x faster than mac and 108x faster than pure
RV32I.
The benchmark arrays are word aligned (GCC aligns static arrays), so
loads run in word mode.

Lessons:
In int8, the "vector MAC" as written (vsext + vmacc at e32) loses to
widening multiply + widening reduction (vwmul + vwredsum). The
widening path works on narrow elements, so it makes fewer passes and its
strips are twice as long. On an element-serial machine the number of
element passes per MAC is the cost model: about 3 for widening, 3.5+
for vmacc.
The int16 accumulator trap: vwmacc (8 -> 16) would overflow after two
-128*-128 terms. That's why the kernel reduces to int32 every strip, and
why Zvqdotq (4-way int8 dot into int32) exists.
tu vs ta matters for the vmacc kernel: partial sums above vl must
survive the last, shorter strip.

Next options: 4 x e8 lanes per clock, pipelined loads at 1 word/cycle,
chaining, or a custom vqdot-style 4-way int8 dot per 32-bit lane (since
binutils lacks Zvqdotq, via .insn).

## 2026-11-29 — [06][07][08] a pipelined core, and the extensions ported to it

Picking a pipelined core. Candidates: PicoRV32 (multi-cycle, not
pipelined); DarkRISCV (2/3 stages, "one night" code); Hazard3 (3 stages,
production quality, RP2350, AHB-lite bus, already has M, many files);
Ibex (SystemVerilog, too heavy for Icarus); VexRiscv (generated
SpinalHDL). Chosen: pipeline7.v from Bruno Levy's learn-fpga "episode
II: pipelining". It's the same author and style as Quark, a textbook
5-stage F/D/E/M/W with forwarding and static branch prediction, CPI
about 1.2, plain Verilog, 685 lines, and the tutorial (PIPELINE.md)
explains each step. Later steps (gshare, RAS, RV32M) were left out, so
mul could be added here. Vendored in vendor/learn-fpga-pipeline/
(pipeline7.v, riscv_disassembly.v, LICENSE; commit f5ada24).

Common changes:
common/sim/soc_h.v is a Harvard bench: one RAM with two ports (I read,
D read/write), with the same memory map, devices and plusargs as soc.v.
soc.v is untouched.
rules.mk gets EXP_BENCH (default soc.v) and -I$(EXP)/rtl for iverilog.
mactest, dot8_mac, vtest, dot8_rvv and dot8_vmacc, plus the headers
xmac.h and rvv.h, were copied into common/sw for use by 07/08. 04/05
keep their own frozen copies, which they find first.
mactest gained 4 pipeline-hazard checks.

06, the pipeline adapted only:
Under Icarus nothing works until DE/EM/MW_instr are reset to NOP,
EM_JumpOrBranchNow to 0, and the register file is initialised. The
tutorial used Verilator, which zero-fills. X values on the
instruction/flush signals never clear.
Upstream bug found by lint (BLKSEQ): MW_CSRresult was assigned with '='
in a clocked block, a simulation race with the register-file write on
the same edge (the same class as our earlier reset race). Fixed with
'<='. The numbers didn't change; Icarus happened to order it right.
Results: hello 459 cycles (Quark 1177). dot8 RV32I takes 124.6
cycles/MAC (Quark 418), 3.35x, at CPI 1.10 with 89% of branches
predicted.

07, + Zmmul + mac:
mac in a pipeline needs a third register read, forwarding from M and W
into the third operand, and rd in the load-use hazard check. writesRd
had to exclude unknown custom-0 ops.
Mutation check on the rd forwarding/hazard paths: all three caught,
two of them only by the new mactest checks.
Results: dot8 with mul is 8.05 cycles/MAC (06: 124.6; Quark 03: 26.1).
dot8_mac has exactly the same cycles, with 1280 fewer instructions. The
mul loop has addi between lb and mul, so no stall; the mac loop uses the
lb result right away, a load-use stall: 7 instructions + 1 stall = 8.
Lesson: on a pipeline, cost = instructions + hazards, and the compiler
can't schedule around opaque inline asm.

08, + the RVV vector unit:
vu.v from 05, plus an idle output. A vector instruction in E freezes
F/D/E until done, and M/W get bubbles. The unit owns the D port while
not idle (M is a bubble by then). Its rs1 is the forwarded E_rs1. On
done, rd is zeroed unless there is a scalar result.
vtest passes 233/233. Mutation check: unforwarded rs1, no rd zeroing,
and no M bubble are all caught by vtest. dot8_rvv alone misses the M
bubble one.
Results: dot8_rvv is 3.46 cycles/MAC (Quark 05: 3.88, only 1.12x);
dot8_vmacc is 5.07. The element-serial vector unit dominates (Amdahl);
the pipeline only speeds up the scalar glue.

Summary, dot256 cycles per MAC:
Quark: RV32I 418, mul 26.1, mac 23.1, rvv 3.88.
Pipeline: RV32I 124.6, mul 8.05, mac 8.05, rvv 3.46.

Next options: a faster vector unit (4 x e8 lanes per clock, 1-word/cycle
loads, chaining); decoupled vector issue, where the scalar pipeline keeps
going while the unit works; scheduling the mac kernel (unroll or move the
loads earlier) to get mac's cycle back; later steps of the tutorial
(gshare, RAS).

## 2026-11-29 — research: which LLM fits a Tang Nano 20K / ULX3S 85F

The full plan is in docs/llm-plan.md. Findings:

Board limits:
Tang Nano 20K (GW2AR-18): 20,736 LUT4, about 103 KB BSRAM, 48 DSP, 8 MB
SDRAM (32-bit, in package).
ULX3S 85F (LFE5U-85F): about 84K LUT4, about 468 KB EBR, up to 156 DSP,
32 MB SDRAM (16-bit, up to 166 MHz).

Model: Karpathy's llama2.c tinyllamas, a Llama 2 architecture trained on
TinyStories (MIT).
stories260K: about 280 KB at int8, about 0.26M MACs/token plus
attention. It fits the ULX3S entirely on chip and the Tang via SDRAM.
This is the first target.
stories15M: about 16 MB at int8, 15M MACs/token (60% in the classifier).
ULX3S only, bandwidth-capped at about 7 tok/s.
A custom-trained model of 2-3M parameters (vocab 4096) would suit the
Tang.

TFLM: there is no ready-made LLM, and no reference for a KV-cache
transformer on TFLM. It can be done as a stateless single-step graph
(KV cache in/out). Being integer-only suits our FPU-less core. Plan: an
own C runtime (from runq.c) as the main track, TFLM int8 + custom kernels
as the comparison track.

Biggest issue found: no FPU. runq.c's softmax/RMSNorm/RoPE are fp32, and
on soft-float the expf calls alone would cost about 10-20M cycles per
token, against about 1M for the matmuls. Plan: integer-only first, Zfinx
later as an experiment.

Gaps to close first: bench RAM (64 KB, about 400 KB needed), a Verilator
build (Icarus would take 10-40 s per token), make synth for ECP5/Gowin.

## 2026-11-29 — [09] stories260K runs on our RTL, integer-only

Decision: Track A (our own runtime from llama2.c), integer-only.
Opcodes for the slow ops come in the next experiment.

Setup: python3 + numpy added to the image (for the model export).
models/ (gitignored) holds stories260K.bin and tok512.bin from
huggingface karpathy/tinyllamas (MIT):
sha256 b0a507e7ad0f626624f17112325e66691f9076d622e1d3274d103d00299f2696
and 037cb335abb25d1fa9e8ecae30ed2a3a8ace9302862ebcdc05d51a6bbb10c312.
llama2.c run.c was vendored (commit 350e04f) as the float reference.
Config from the header: dim 64, hidden 172, 5 layers, 8 heads, 4 KV
heads, vocab 512, seq 512, shared classifier, 264128 floats,
max |w| = 4.43.

References: run.c greedy (temperature 0) on the host, plus a numpy
float32 reimplementation in tools/export.py. The two produce identical
text over 120 positions.

Integer runtime (common/sw/llm): Q16 residual, int8 matmuls (per-row
weight scale as multiplier + shift, power-of-two activation scale),
integer sqrt for RMSNorm, Q30 RoPE tables, exp via a 2^x table, sigmoid
table, int8 KV cache with per-head shifts. The same C builds for host
and target.
Accuracy over 200 positions: teacher-forced top-1 agreement 96.5%
(193/200). Free-running, identical for 61 tokens, then a different but
coherent story.

Bare metal: GCC emits memset/memcpy calls even with -ffreestanding (an
"= {0}" array initializer), so main.c provides them.
QEMU: the story prints and the token hash matches the host golden.

Common changes:
The RAM size is a parameter: link.ld uses
LENGTH = DEFINED(__ram_size) ? __ram_size : 64K, rules pass --defsym
and pad the hex to RAM_KB, and soc_h.v takes `RAM_KB (default 64) with
range-checked address decoding.
New exp.mk knobs: EXP_RAM_KB, EXP_SIM (icarus | verilator), EXP_SIMARGS.
SIM=verilator: verilator --binary --timing on the same testbench and
bench, unchanged. It builds in about 2 s and runs at about 2.6M
cycles/s, about 50x faster than Icarus. Cross-checked on hello, vtest
and dot8_rvv: the CPU counters are identical (bench counter off by one
at time 0).
make llm-gen does fetch, export, host build, reference, compare and
expect.h.

Results on RTL (exp 09 = the 08 core, 1 MB RAM, Verilator), 32
positions:
3.29M cycles/token, CPI 1.05, hash matches the host golden.
That's about 15 tok/s at 50 MHz.
matmul 72%, attention 17%, quantize 7%, rmsnorm + ffn nonlinearity +
rope about 3%.
Footprint about 400 KB.

Lesson: profile before adding opcodes. With table-based exp and sigmoid,
the "slow" nonlinear ops are 3% at 32 positions. The matmul (plain C,
about 9 cycles/MAC) is 72%, so the RVV kernel (3.5 cycles/MAC) is the
first lever. Attention grows with position and becomes the second.

## 2026-11-29 — [09] interactive: prompt from stdin, story to stdout

The batch llm program has its prompt compiled in (encoded on the host).
New: common/sw/llm_chat reads the prompt from the UART and encodes it on
the target.

What it took:
llm_encode() in C: llama2.c encode() with byte-wise lookups, the same
algorithm as export.py. Merge priority comes from SCORE_RANK (the dense
rank of the float scores, since only their order matters and the target
has no floats). Checked against Python on 4 prompts in make llm-gen.
A UART RX in soc_h.v, at 16550 register positions like QEMU virt: RBR
read = $fgetc(stdin) (works in both Icarus and Verilator, blocking, EOF
reads as 0x04), and LSR at 0x10000005 = 0x61. The core's byte load from
0x10000005 arrives on lane 1 of the word, which is why the bench
returns 0x61 << 8.
make chat (host), make chat E=09 (RTL), make qemu E=09 P=llm_chat.
Docker now always gets -i, plus -t when stdin is a terminal, so stdin
reaches the simulator. QEMU has no time limit for llm_chat.
memset/memcpy moved from main.c into llm.c (riscv only), so both
programs have them.

Gotcha: a piped prompt into QEMU hangs after the story. A UART has no
EOF; QEMU just stops delivering bytes. Interactively, Ctrl-D in QEMU's
raw-mode terminal is the byte 0x04, which the chat takes as quit. When
piping, append \004.

Results: the "The dog" story is identical on the host and on QEMU. The
chat on QEMU runs 128 positions at 3.25M cycles/token (QEMU's rdcycle is
not real cycles; the RTL number is the reference).

RTL chat (make chat E=09, prompt "Lily" piped in): the same story as QEMU
and the host. 128 positions at 4.7M cycles/token (32 positions: 3.3M, so
attention grows with position). 602M cycles, about 4 minutes in
Verilator.

Two bench bugs found by that run:
The tb printed "predicted ok 13%". nbPredictOk*100 overflowed 32-bit
integers at 61M branches. 09's tb now computes it in real arithmetic.
06-08 never get near that many branches, so their committed tbs stay as
they are.
Verilator warned INITIALDLY: it runs "reset_n <= 1" in an initial block
as a blocking assignment, which brings back the reset race we fixed for
Icarus. That was the cause of the off-by-one bench counter between the
two simulators. soc_h.v now releases reset from a clocked register on
the same (4th) edge. Icarus numbers are unchanged, and Verilator now
matches them exactly, bench counter included (hello 459, dot8_rvv 39276).

## 2026-11-29 — [09] instruction-level profile of the LLM

New tooling:
common/sim/prof.v hooks the retire point (MW_instr leaving W). Per
instruction address it records retirements and cycles (cycles since the
previous retirement, so stalls and bubbles are charged to the
instruction that waited). With +prof it writes prof.txt in final.
common/tools/profile.py turns that into a report: by function and by
source line (addr2line -i, inlined frames attributed innermost),
instruction mix, hottest instructions with disassembly.
make prof E=09 P=llm.
Hooked into exp 09's tb, which is a change to a committed experiment,
but additive and inactive without +prof. All results are unchanged.
Build-rule bug found: headers and gen/ files weren't dependencies, so
make llm-gen LLM_STEPS=128 didn't rebuild the ELF and the "128" run was
really the old 32-position binary. Fixed (LLM_DEPS plus *.h in
prog_rules).

Results at 128 positions: 602.7M cycles, 4.71M cycles/token, CPI 1.07.
The matmul MAC loop (8 instructions per MAC, all CPI 1.00) is 44%.
Attention value accumulation is 32%, of which about 110M cycles is the
64-bit shift helper: shr() isn't inlined at -Os, the int64 shift goes
to libgcc __ashldi3, about 42 cycles per shift, 2.6M calls. Other
64-bit shifts are 8%. q.k dot 3.5%, exp 2%, quantize 2%, all nonlinear
ops together 1.5%.
At 32 positions: matmul 63%, shifts 19%, attention small.
Full analysis and opcode ranking: docs/profile-exp09.md.

Lessons:
The pipeline is fine (CPI 1.07). The cost is instruction count, so
opcodes must remove instructions: a packed dot4 (6 instructions per 4
MACs instead of 8 per MAC) is worth about -36%.
A third of the time is a software artefact (64-bit shifts through
libgcc), so fix it in C before building hardware for it.
The "slow" nonlinear ops are 1.5-3%. Opcodes for them don't pay yet.

## 2026-11-29 — [10] inference opcodes dot4 and mulsr

Both opcodes were chosen from the exp 09 profile. Semantics and C
reference are in common/sw/rt/xops.h.
dot4 rd, rs1, rs2 (custom-0, funct3=001): rd += sum of 4 x s8*s8.
mulsr rd, rs1, rs2, rs3 (custom-1, R4): rd = low 32 bits of
round((int64) rs1*rs2 >> rs3), with rs3 a signed shift. That is my C
shr(a*b, s) exactly, so requantization stays bit-exact.

Hardware (exp 10, from 09):
dot4: four 8x8 multipliers plus an adder tree in E, with the
accumulator via the third read port.
mulsr: the Zmmul multiplier in signed mode plus a 64-bit rounding
barrel shifter in E.
The third read port became "operand 3" (r3Id: rs3 for mulsr, rd for
mac/dot4) for the read, both forwarding paths and the load-use check.
writesRd excludes unknown custom-0/1 ops.

Software, three variants of common/sw/llm:
llm: unchanged.
llm_sw: inline 64-bit shifts. The same tokens as llm, verified on the
host over 200 positions.
llm_x: dot4 + mulsr. p.v rounds per term to stay 32-bit, so it has its
own golden, gen/expect_x.h. 97.0% teacher-forced agreement (default
96.5%).
make llm-gen builds and checks all three host variants.

Tests: xtest (1903 checks against the C reference, including hazards on
each operand). mactest and vtest still pass. Mutation check: all six
mutations caught. The rs3 load-use one was caught only by its dedicated
check (1 failure).

Results, cycles per token:
32 positions: llm 3.29M, llm_sw 2.84M, llm_x 0.912M.
128 positions: llm 4.71M, llm_sw 3.73M, llm_x 1.20M.
So the opcodes make it 3.9x faster on a full story, and the software
shift fix alone is worth 21%. All hashes match the host golden.

New hotspots (llm_x, 128 positions): the dot4 matmul loop is about 48%
(lw lw dot4 stalls one cycle on load-use, and the loop overhead equals
the work), attention p.v about 16%, quantize about 9%, exp about 5%.

Result change in an older experiment: the int8 arrays are now word
aligned (dot4 needs it). Exp 09's llm went from 105,472,675 to
105,515,028 cycles (+0.04%) with the same hash. make compare otherwise
unchanged (01-09).

## 2026-11-29 — [12] memory-mapped matmul accelerator, N parallel dot4 lanes

Question: can the matmul run on several dot4 "kernels" in parallel, with
the CPU orchestrating them? Went straight to the accelerator (exp 11 is
left free for the software-only unrolled-loop baseline).

Design: rtl/accel.v, on the data bus next to the bench (tb.v splits the
D port by address and muxes the read data with a registered select).
LANES dot4 lanes, each with its own weight bank. The activation vector
(at most 64 words) is broadcast to all lanes. Lane k computes rows k,
k+LANES, ..., so lanes never combine partial sums. A two-stage
pipeline: S0 reads act and the bank word, S1 does dot4 + accumulate and
writes OUT at a row's end. BUSY lasts exactly ceil(ROWS/LANES)*COLS/4 + 1
cycles. The CPU core is exp 10's, unchanged.
Register map, driver and a C model of the device are in
common/sw/rt/accel.h. Host builds run the same driver code against the
model.

Software: LLM_ACCEL in llm.c. llm_accel_init copies the 36 weight
matrices into the banks once (row r in bank r % LANES). matmul then
writes act, starts, polls, and requantizes OUT with mulsr. The
accumulators equal dot4's, so llm_accel shares llm_x's golden. On the
host, llm_host_a's 200 tokens are identical to llm_x's (checked in
make llm-gen).
make: LANES=1|2|4|8|16 is an RTL build parameter, with its own build
directory per value (new EXP_TAG knob in rules.mk, empty for every other
experiment, so their paths and results don't change).

Tests: acceltest (1000-1076 checks depending on LANES) covers shapes
around the lane count, the bank ends, two resident matrices, writes and
starts while busy, and the exact BUSY time. It passes for all five lane
counts. Icarus agrees with Verilator cycle for cycle (3,241,890), but
Icarus takes about 5 minutes for acceltest with the 264 KB of banks, so
use Verilator.
Mutation check, all eight caught (acceltest at 8 lanes; failures out of
1036): a lane's byte 3 multiplied unsigned (969), accumulator not cleared
at a row start (1008), BUSY cleared one cycle early (15, via the exact
busy-time checks), the last partial row group dropped (63), OUT always
read from lane 0 (833), act writes accepted while busy (120), the bank
pointer skipping a word at each row end (822), the tb's read-mux select
unregistered (the CPU hangs in its BUSY poll; TIMEOUT).

Results, cycles/token, all hashes match the host golden:
32 positions: llm_x 912K; llm_accel 450K (1 lane), 418K (2), 401K (4),
393K (8), 389K (16).
128 positions: llm_x 1.20M; llm_accel 741K (1 lane), 684K (8), 680K (16).
The one-time weight upload takes 0.78-1.05M cycles.

What I learned:
- One lane already halves the token time. The win is removing the
  CPU's loop overhead (exp 10: 8 cycles per dot4; the lane: 1), not
  parallelism.
- Extra lanes barely help. At 8 lanes, matmul is 1.92M cycles at 32
  positions, but the accelerator is busy for only 263K of them. The rest
  is the CPU feeding it: activation writes, polling, and reading +
  requantizing 3,512 rows per token. The parallel part shrinks, the
  serial part stays: Amdahl.
- The busy count checks the design: at 1 lane, 64,868 cycles per token =
  64,832 dot4 + 36 starts.
- Now the CPU-side code dominates: attention p.v about 31% (128
  positions), quantize + sat8 13%, exp 9%.

make compare: everything passes, and 01-10 are unchanged (exp 09 llm
105,515,028; exp 10 llm_x 29,308,896, the same as exp 12's llm_x). The
common/ changes are behind LLM_ACCEL or an empty EXP_TAG.

Next: requantization (and int8 quantization) inside the lanes, so the
CPU stops touching every output row; attention on the accelerator;
overlap the independent q/k/v matmuls; synthesize accel.v for the
ULX3S. 264 KB of banks fit its EBR, but not the Tang Nano 20K's.

## 2026-12-03 — [13] int4 dot-product opcodes

Goal: see what int4 needs from the ISA, not accuracy. Derived from exp 10
(CPU only, no accelerator).

Opcodes (custom-0, accumulate into rd; xops4.h has the C reference):
dot4w4l / dot4w4h (funct3 010 / 011): int8 activations x int4 weights,
using nibbles 0-3 / 4-7 of rs2.
dot8w4a4 (funct3 100): int4 x int4, 8 MACs per instruction.

Why W4A8 is a pair: one instruction would need 8 activation bytes (two
registers), the weight word and the accumulator. That's 4 reads, and the
register file has 3 ports. The pair costs no new arithmetic: the nibbles
are sign-extended and muxed into dot4's four 8x8 multipliers. dot8w4a4
adds eight 4x4 multipliers and an 11-bit adder tree. All are grouped as
isDOTX in writesRd, readsRs2 and readsRd.

Model: export.py writes gen/model_w4.c (wq..w3 as int4, per-row scale,
rows padded to 8 elements). gen/model.c is byte-identical to before
(sha checked). llm.c gained LLM_W4 and LLM_W4A4. The call sites now use
a LAYER_MM macro that expands to exactly the old call for the other
builds. Host accuracy against float: W4A8 88.5%, W4A4 62.5%
teacher-forced top-1 (int8: 96.5%).

Tests: x4test, 1450 checks (edges, random, hazards on every operand,
chains) plus a kernel benchmark.
Mutation check, all seven caught (failures out of 1450): dot4w4h
using the low nibbles (397), nibble 3 zero-extended instead of
sign-extended (389), dot8w4a4 lane 7 unsigned (296), dot8w4a4's result
routed to dot4's (426), the new ops missing from writesRd (1194), from
readsRd (2: only the two accumulator load-use checks see it) and from
readsRs2 (65). The Icarus cross-check of x4test (6.9M cycles) didn't
finish within 20 minutes, so Icarus vs Verilator agreement is not
confirmed for exp 13.

Kernel, 64 x 256 matvec, cycles per MAC: int8 dot4 2.03; int4 in plain
C 8.03 (4x slower than int8!); dot4w4l/h 1.16; dot8w4a4 1.03.
LLM, 32 positions, cycles/token: llm_x 912K, llm_w4 755K, llm_w4a4 721K.
All hashes match.

The LLM gains less than the kernel. The rows are 64 wide (8 weight
words), so the per-row requantization and loop setup weigh heavily. The
int4 inner loop also stalls once per word (lw -> dot4w4h). The int8
classifier is 12.6% of the MACs but now about 20% of the matmul time.

make compare: everything passes, and 01-12 are identical to before,
cycle for cycle (the LAYER_MM macro expands to the old calls; gen/model.c
is unchanged).

Lesson: a narrow data type is only a win if the ISA can consume it.
Without the opcodes, int4 halves the memory but costs 4x the time.

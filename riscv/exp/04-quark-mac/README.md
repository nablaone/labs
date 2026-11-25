# 04-quark-mac: 03 + custom mac rd, rs1, rs2 (rd += rs1*rs2)

Derived from: 03-quark-zmmul (Quark + Zmmul). Changes for 04 in
rtl/femtorv32_quark.v are marked [exp04].

What changed:

One instruction: mac rd, rs1, rs2 computes rd = rd + rs1*rs2, keeping
the low 32 bits. Encoding: custom-0 (0x0B), R-type, funct3=000,
funct7=0. For example, mac a0, a1, a2 = 0x00c5850b. rd is the
accumulator, so the compiler can keep as many accumulators as it has
registers. That's the RISC-V convention (T-Head th.mula, PULP p.mac).

A third register-file read: rdVal <= registerFile[rd] in WAIT_INSTR, in
the same cycle as rs1 and rs2. It costs no cycles in simulation. On an
FPGA it means a third copy of the register-file RAM.

Datapath: the 03 multiplier plus one new 32-bit adder (rdVal + product),
fed into write-back. It takes 3 cycles, like any ALU op.

Decoder: JAL is again a full opcode compare. Quark's instr[3] shortcut
aliases every custom opcode (the same fix as in 02). Other custom-0
funct3 values are NOPs.

Software:

sw/rt/ops.h has an assembler macro (so "mac a0, a1, a2" works) and
mac(acc, a, b) as inline asm with a "+r" accumulator.

sw/dot8_mac is the common dot8 benchmark with only its dot() kernel
replaced. The data, checks and timing are identical, through
DOT8_CUSTOM_KERNEL in common/sw/dot8/dot8.c.

sw/mactest has 22 checks against mul+add: the multest pairs with a
non-zero accumulator, 32-bit wrap-around, and aliasing (rd==rs1,
rd==rs2, rd==rs1==rs2, where the third read must return the old rd).
It also checks that mac x0 leaves x0 at zero. Mutation check: forcing
rdVal to 0 makes 21 of the 22 fail.

Results (make run E=04):
hello, multest and mactest pass. hello takes 1177 cycles, the same as
every other experiment.
dot256: dot8 (mul + add) takes 6686 cycles, 26.1 per MAC; dot8_mac
takes 5918 cycles, 23.1 per MAC. 1.13x faster.
dense16x64: 27286 cycles (26.6 per MAC) against 24214 (23.6 per MAC).
1.13x faster.

Why only 13%: the loop goes from 8 instructions to 7 (add, add, addi, lb,
lb, mac, bne = 2x4 + 5x3 = 23 cycles). mac removes exactly one add. The
remaining cost is addressing, two byte loads, and loop control, all per
MAC. A packed dot4 attacks that, with one lw for 4 bytes and 4 MACs per
instruction.

# 03-quark-zmmul: Quark + Zmmul (mul, mulh, mulhsu, mulhu)

Derived from: 01-femto-quark. Every change in rtl/femtorv32_quark.v is
marked [exp03].

What changed. Zmmul is the multiply-only subset of the standard M
extension: mul, mulh, mulhsu and mulhu. Because it is standard, the
compiler emits it by itself (EXP_MARCH := rv32i_zmmul) and the C code
doesn't change.

Decode: M instructions are ALUreg with funct7=0000001, so
isMULDIV = isALUreg & instr[25].

Datapath: one 33x33 signed multiplier. Each operand is sign- or
zero-extended by one bit depending on funct3, so a single signed
multiplier covers all four ops. mul takes bits 31:0 of the 66-bit
product, the mulh* ops take bits 63:32. The result is muxed in after the
original ALU output.

No extra cycle. rs1 and rs2 are already registers by EXECUTE, so the
product settles in the same cycle the adder's does. On an FPGA this is a
long combinational path, mapped to DSP blocks. If timing fails, pipeline
it or make it bit-serial, in the style of Quark's shifter.

Gotcha: mulh (funct3=001) and divu (101) share their funct3 with the
shifts, so they would have started the serial shifter. The shifter
start and the wait are now gated with ~isMULDIV.

div/divu/rem/remu are not in Zmmul. With no trap available, they write 0.

Results (make run E=03):
hello passes in 1177 cycles, identical to 01.
multest passes all 68 checks. The vectors come from Python on the host,
and QEMU agrees. On 01 the same test fails 57 of 68, which shows the
test can tell the difference.
dot8: dot256 takes 6686 cycles, 26.1 per MAC (01: 106936, 418 per MAC),
16x faster. dense16x64 takes 27286 cycles, 26.6 per MAC (01: 429542),
15.7x faster.

Where the 26 cycles go. The inner loop is 8 instructions per MAC: add,
add, lb, lb, addi, mul, add, bne. Two loads at 4 cycles and six others at
3 cycles give exactly 26. The multiply is now 1 of 8 instructions, so the
loop overhead around it is what a custom dot4 or streaming dot needs to
remove.

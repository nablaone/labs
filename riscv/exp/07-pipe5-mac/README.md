# 07-pipe5-mac: 06 + Zmmul + custom mac

Derived from: 06-pipe5. Changes are marked [exp07].

Zmmul (mul, mulh, mulhsu, mulhu): one 33x33 signed multiplier in E,
combinational, so it adds no stall (the design from 03). div/rem write 0.

mac rd, rs1, rs2 (custom-0, funct3=000) computes rd = rd + rs1*rs2. The
pipeline needs more for it than Quark did:
A third register-file read (DE_rd).
Forwarding into the third operand, from M and from W, exactly like
rs1/rs2, so a chain of macs on one accumulator runs back to back.
The load-use hazard check includes rd (readsRd), so lw a0; mac a0,... stalls
one cycle.
writesRd excludes the other custom-0 funct3 values. Upstream's writesRd is
"not a store or branch", so an unknown opcode would write garbage.

Tests: common/sw/mactest gained 4 pipeline checks (mac->mac, mac->nop->mac,
addi->mac, lw->mac), now 26 checks in total. Mutation check: removing rd
forwarding from M makes 24 fail, removing it from W makes 2 fail (both
new checks), and removing the rd load-use hazard makes 1 fail (new). All
three are caught.

Results (make run E=07):
dot8 with mul: dot256 2062 cycles, 8.05 per MAC (06: 124.6, 15.5x; Quark
03: 26.1, 3.2x). dense16x64 8472 cycles, 8.27 per MAC.
dot8_mac: exactly the same cycles as mul, with 1280 fewer instructions
retired.

Why mac gains nothing here: the mul loop is 8 instructions with an addi
between the second lb and the mul, so there's no stall. The mac loop is 7
instructions, but mac uses the second lb's result immediately, which is a
load-use stall. 7 + 1 = 8. On a multi-cycle core the cost is the
instruction count; on a pipeline it's instructions plus hazards, and the
compiler can't schedule around opaque inline asm. Unrolling, or putting
the loads further from the mac, would recover the cycle.

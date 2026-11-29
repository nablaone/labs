# 10-pipe5-xops: 09 + inference opcodes dot4 and mulsr

Derived from: 09-pipe5-llm. Changes in rtl/pipeline7.v are marked
[exp10]. The opcodes were chosen from the exp 09 profile
(docs/profile-exp09.md). Their semantics and C reference are in
common/sw/rt/xops.h.

dot4 rd, rs1, rs2 (custom-0, funct3=001): rd += the sum of 4 x s8*s8 over
the byte lanes. Four 8x8 signed multipliers and an adder tree in E. The
accumulator is rd, read through mac's third read port, with the same
forwarding paths.

mulsr rd, rs1, rs2, rs3 (custom-1, R4, funct3=000, funct2=00):
rd = low 32 bits of round((int64) rs1*rs2 >> rs3), with rs3 a signed
shift (<= 0 shifts left). It is TFLM-style requantization in one
instruction. The 33x33 Zmmul multiplier is switched to signed x signed,
followed by a 64-bit rounding barrel shifter, all combinational in E.
This is the longest path in the core, so it's a candidate for pipelining
once fmax is measured.

The third read port is now "operand 3", with index r3Id: rs3 for mulsr,
rd for mac/dot4. Forwarding (from M and W) and the load-use check
compare against r3Id. writesRd excludes unknown custom-0/1 ops.

Software, three builds of the same runtime (common/sw/llm):
llm: exp 09's code.
llm_sw: + LLM_FAST_SHR. The 64-bit shifts are inlined as 32-bit halves
instead of a non-inlined helper plus libgcc. It produces the same tokens
as llm, so it shares its golden.
llm_x: + LLM_XOPS. The matmul and q.k use dot4. Requantize, scores,
softmax, the quantizer and SiLU use mulsr. Attention p.v rounds per term
(so it stays in 32 bits), so llm_x has its own golden, gen/expect_x.h.
Accuracy over 200 positions: 97.0% teacher-forced top-1 (default:
96.5%), first free-running divergence at token 62, as for the default.
The int8 arrays (weights, activations, KV cache) are now word aligned,
since dot4 loads 4 bytes at a time.

Tests: common/sw/xtest has 1903 checks against the C reference: edge
lanes, wrap-around, mulsr shifts from -70 to 70, random operands, and
hazards on every operand (dot4's accumulator and mulsr's rs3, forwarded
from M and W, plus load-use). mactest still passes (mac shares the
reworked third operand). Icarus and Verilator agree on xtest cycle for
cycle.
Mutation check, all six caught: dot4 lane 3 unsigned (173 failures),
mulsr without rounding (295), mulsr multiplying unsigned (235), mulsr
reading rd instead of rs3 (1144), the load-use check ignoring rs3 (1,
the check written for it), M forwarding comparing rd instead of r3 (170).

Results (Verilator, prompt "Once upon a time", all hashes match the host
golden):
32 positions: llm 3.29M cycles/token, llm_sw 2.84M (-14%), llm_x 0.912M
(3.6x faster than llm).
128 positions: llm 4.71M, llm_sw 3.73M (-21%), llm_x 1.20M (3.9x faster
than llm, 3.1x faster than llm_sw).
At 40 MHz on a ULX3S, llm_x would do about 44 tok/s (short story) or
33 tok/s (128 positions), if the core still closes timing at 40 MHz
with mulsr in E.

The llm_x profile at 128 positions (154M cycles), from make prof E=10
P=llm_x:
The matmul loop with dot4 is about 48%. Its lw lw dot4 sequence stalls
one cycle per dot4 (load-use, CPI 1.33 on dot4), and the loop overhead
(two addi, bne) is now as large as the work.
Attention p.v (one mulsr per element) is about 16%, and exp is about 5%.
quantize + sat8 is about 9%.
Next levers: unroll and schedule the dot4 loop (hide the load-use,
amortise the loop overhead), a packed p.v (dot-style) for attention, and
Zbb (max/clz) for the quantizer.

# Where exp 09 burns its cycles (stories260K, integer-only, plain C)

Measured with the instruction-level profiler (common/sim/prof.v, make
prof E=09 P=llm). Every retired instruction is charged its own cycle
plus any stall or bubble before it. Source lines come from addr2line
with inlining. Core: exp 09 (5-stage pipeline, Zmmul, mac, RVV; the
llm code uses none of the custom/vector ops yet). Overall CPI 1.07,
branch prediction 87%, so the pipeline is not the problem: the
instruction count is.

## 128 positions (a full short story): 602.7M cycles, 4.71M cycles/token

1. Matmul MAC loop (llm.c:72): 266M cycles, 44%.
   8 instructions per MAC: add, add, lb, lb, addi, mul, add, bne. All
   run at CPI 1.00, so there are no stalls to recover; only one of the
   eight does arithmetic. 259K MACs per token, the model's parameter
   count.
2. Attention value accumulation, o[i] += p * v[i] << sv (llm.c:190):
   about 195M cycles, 32%.
   85M of that is the loop itself. About 110M is the 64-bit shift helper
   it calls 2.6M times. shr() is not inlined at -Os, and an int64 left
   shift goes to libgcc __ashldi3, so one shift costs about 42 cycles.
   It grows linearly with position (sum over t <= pos).
3. Other 64-bit shifts (matmul requantize, quantize, rmsnorm, rope):
   about 50M, 8%.
4. Attention q.k dot (llm.c:175): 21M, 3.5%. exp: 12M, 2%. Both grow
   with position.
5. Quantize (max-abs, bit length, saturate): about 12M, 2%.
6. Everything "nonlinear" (rmsnorm, isqrt, RoPE, sigmoid/SiLU, the
   reciprocal divisions): about 10M, 1.5%.

Instruction mix (by cycles): alu-reg 30%, load 21%, alu-imm 19%,
branch 10%, mul 8%, store 7%, jump 4.5%.

## 32 positions: 105.4M cycles, 3.29M cycles/token

Matmul 63%. 64-bit shift helpers 19%. Attention is small (the sums over
t are short).

## What this says about new opcodes

Ranked by cycles they could remove at 128 positions:

1. A packed int8 dot product, dot4 rd, rs1, rs2: rd += sum of 4 x
   s8*s8 (like P-extension smaqa / PULP pv.sdotsp.b). The loop becomes
   lw, lw, dot4, addi, addi, bne: 6 instructions per 4 MACs instead of 8
   per MAC. The MAC loop goes from 266M to about 50M (-36% of the
   total). It also fits q.k (head size 8 = two dot4). The hardware is 4
   small 8x8 multipliers and an adder tree in E, cheap in DSP blocks.
   For comparison, the existing element-serial RVV unit would give 3.5
   cycles/MAC (about 115M), so a scalar dot4 beats it on this core.
2. Fix the 64-bit shifts in software first (free): inline them and use
   32-bit paths where the range allows. That should recover most of the
   ~160M (-25%). Then, if requantization is still hot, an opcode for it:
   a rounding multiply-and-shift (TFLM's MultiplyByQuantizedMultiplier
   in one instruction; an R4-format "rd = round(rs1*rs2 >> rs3)" is the
   natural fit).
3. Attention p.v restructure (algorithmic): with one shared scale per
   head instead of a shift per position, the inner loop is a plain
   int32 MAC that dot4/mac or RVV can take.
4. Zbb (standard: clz, max, min, sext): the compiler emits these by
   itself with -march=..._zbb. Small (about 2%: quantize, bit length,
   argmax), but a cheap, standard extension.
5. exp / sigmoid / rsqrt opcodes: about 2-3% today. Not worth it yet.
   (ReLU isn't used at all: this model uses SwiGLU/SiLU.)

Estimate with 1 + 2 + dot4 for q.k: 602.7M down to about 240M, so about
1.9M cycles/token at 128 positions (2.5x). At 40 MHz on the ULX3S that's
about 21 tok/s. After that, attention p.v becomes the largest item.

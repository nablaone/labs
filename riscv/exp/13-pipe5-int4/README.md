# 13-pipe5-int4: exp 10 + int4 dot-product opcodes (dot4w4l/h for int8 x int4, dot8w4a4 for int4 x int4)

Derived from: 10-pipe5-xops (the CPU-only line; exp 12's accelerator is
not included). Changes in rtl/pipeline7.v are marked [exp13]. Semantics
and C reference: common/sw/rt/xops4.h.

The opcodes (custom-0, R-type, accumulate into rd):

dot4w4l rd, rs1, rs2 (funct3=010): rd += sum_k s8(rs1.byte[k]) *
s4(rs2.nibble[k]), k = 0..3. dot4w4h (funct3=011) is the same with
nibbles 4..7. That's int8 activations x int4 weights ("W4A8"): one weight
word holds 8 weights, and the l/h pair consumes it against two activation
words.

dot8w4a4 rd, rs1, rs2 (funct3=100): rd += sum_k s4(rs1.nibble[k]) *
s4(rs2.nibble[k]), k = 0..7. int4 x int4 ("W4A4"), 8 MACs per
instruction.

Nibble order: nibble k is bits 4k+3..4k, so a packed array keeps element
order (element 2j in the low nibble of byte j).

Hardware:
- dot4w4l/h add no arithmetic. The four selected nibbles are
  sign-extended to bytes (wiring: copy bit 3 into bits 7..4) and muxed in
  front of dot4's four 8x8 multipliers in place of rs2. The cost is a
  16-bit 2:1 mux (low or high half) and a 32-bit 2:1 mux.
- dot8w4a4 adds eight 4x4 signed multipliers (8-bit products, -56..64)
  and an 8-input adder tree (11 bits), plus the accumulator. A 4x4
  multiplier is about a quarter of an 8x8 one (partial products grow
  with the square of the width), so 8 of them cost about two 8x8s.
- Like dot4, all three read rd as the accumulator through the third read
  port, with the same forwarding and load-use check, and they write rd.
  isDOTX groups them in writesRd, readsRs2 and readsRd.

Why W4A8 is two instructions: 8 int4 weights need 8 int8 activations,
i.e. two registers. With the weight word and the accumulator, that's 4
register reads, and the register file has 3 read ports (rs1, rs2 and the
third one added for mac). Options were a 4th read port (more area: every
port is another 32 x 32-bit read mux), the accumulator held in a hidden
register (state the compiler can't see; exp 04's discussion), or two
instructions that each use half of the weight word. Two instructions cost
nothing in hardware and still halve the weight loads.

Model: export.py now also writes gen/model_w4.c, the layer matrices
(wq..w3) as int4 with a per-row scale (-7..7), rows padded to whole
words (w2's 172 columns become 22 words). The embedding/classifier stays
int8 (dot4). Runtime variants in llm.c:
- LLM_W4: layer matmuls on int4 weights with dot4w4l/h.
- LLM_W4A4: also the activations entering those matmuls go to int4 (the
  int8 vector divided by 16 and packed, once per quant()), with
  dot8w4a4.
Each has its own host golden (gen/expect_w4.h, gen/expect_w4a4.h) from
the C reference semantics. make llm-gen measures their accuracy against
the float model: teacher-forced top-1 88.5% (W4A8), 62.5% (W4A4); int8
was 96.5%. W4A8 still tells a coherent story. W4A4 drifts into
dream-like nonsense from token 13.

Tests: x4test has 1450 checks against the C reference, plus
hand-computed anchors. It covers edge values in every lane, random
operands, accumulator wrap-around, and pipeline hazards: the accumulator
forwarded from M and W, load-use on rs1, rs2 and the accumulator, and a
chained dot4w4l -> dot4w4h -> dot8w4a4 -> dot4 into one register.
Mutation check, all seven caught (failures out of 1450): dot4w4h
using the low nibbles (397), nibble 3 zero-extended instead of
sign-extended (389), dot8w4a4 lane 7 unsigned (296), dot8w4a4's result
routed to dot4's (426), the new ops missing from writesRd (1194), from
readsRd (2: only the two accumulator load-use checks see it) and from
readsRs2 (65). The Icarus cross-check of x4test (6.9M cycles) didn't
finish within 20 minutes, so Icarus vs Verilator agreement is not
confirmed for exp 13.

Kernel benchmark (x4test, 64 x 256 matrix-vector product, plain C loops
at -Os; cycles per MAC, all four checked against a C reference):
- int8 x int8, dot4: 2.03
- int4 weights x int8, plain RV32 + Zmmul (unpacking nibbles in C): 8.03
- int4 weights x int8, dot4w4l/h: 1.16
- int4 x int4, dot8w4a4: 1.03
Without the opcodes, int4 is 4x SLOWER than int8: the memory saving
costs shifts and sign extensions in the inner loop. With them it's 1.75x
faster than int8. Half the weight loads, and twice the MACs per weight
word.

LLM (Verilator, 32 positions, cycles/token, every hash matches its host
golden):
- llm_x (exp 10's build, int8): 912K, of which matmul 18.5M cycles total
- llm_w4 (W4A8): 755K (-17%), matmul 13.5M
- llm_w4a4 (W4A4): 721K (-21%), matmul 12.4M
The layer matrices shrink from 226,560 bytes (int8) to 113,920 (int4,
with row padding).

Why the LLM gains less than the kernel (profile, make prof E=13
P=llm_w4):
- The compiled W4A8 inner loop is
  lw, addi, lw, addi, dot4w4l, addi, lw, dot4w4h, bne: 9 instructions,
  10 cycles per 8 MACs (dot4w4h waits a cycle for the lw before it).
  That's 1.25 cycles/MAC.
- The rows are short (64 columns = 8 weight words), so the per-row work
  weighs heavily: loop setup, requantization (mulsr, loads of M and E),
  the store.
- The int8 classifier (512 x 64, 12.6% of the MACs) is now about 20% of
  the matmul time.
- Everything outside the matmuls is unchanged (attention, quantize,
  rmsnorm: about 45% of the token).

Next levers: unroll the int4 loop and schedule the loads (hides the
dot4w4h load-use, amortises the loop); int4 for the classifier too;
int4 KV cache with dot8w4a4 for q.k (attention is the next hotspot); or
int4 lanes in exp 12's accelerator (8 MACs per bank word).

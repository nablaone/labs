# Plan: an LLM on our RISC-V core, sized for a real FPGA

Status: plan, not started (2026-11-29).

Goal: run a small language model on our own RISC-V core (exp 08:
5-stage pipeline + Zmmul + mac + RVV), within the limits of the board
that will be bought later. Then make it faster through CPU and ISA work.
It's an education project across FPGA, RISC-V, Verilog, inference
optimization and agent-driven hardware development, so each step should
teach something measurable.


## Board limits (the budget)

Sipeed Tang Nano 20K, Gowin GW2AR-18 (QN88):
- 20,736 LUT4, 15,552 FF
- 46 BSRAM blocks x 18 Kbit = 828 Kbit, about 103 KB on chip
- 48 multipliers, 18x18
- 64 Mbit (8 MB) SDR SDRAM, 32-bit, inside the FPGA package
- 32 Mbit QSPI flash
- open toolchain: Yosys + nextpnr-himbaechel + Apicula

Radiona ULX3S 85F, Lattice ECP5 LFE5U-85F:
- about 84K LUT4
- 208 EBR x 18 Kbit = 3744 Kbit, about 468 KB on chip
- up to 156 multipliers, 18x18 (the family maximum; check DS1044 for
  the exact 85F count)
- 32 MB SDR SDRAM (MT48LC16M16, 16-bit, up to 166 MHz)
- flash, SD card, ESP32 on board
- open toolchain: Yosys + nextpnr-ecp5 + Project Trellis

Consequences:
- On the Tang the weights can't live on chip. SDRAM plus a cache is
  mandatory from day one.
- On the ULX3S a ~260K-parameter model fits entirely in EBR. Bigger
  models need SDRAM.
- A soft RISC-V core on these parts runs at roughly 50-100 MHz.
- SDRAM bandwidth caps tokens/s for any model that doesn't fit on chip.
  Every weight is read once per token.


## The model: Karpathy's llama2.c "tinyllamas" (MIT)

Why this family:
- It's the Llama 2 architecture (RMSNorm, RoPE, SwiGLU MLP, grouped-query
  attention, KV cache) in miniature, so the same ops and problems as real
  LLMs.
- It's trained on TinyStories, so even tiny models produce readable
  English stories.
- Reference inference is one C file (run.c in float32, runq.c with int8
  "Q8_0" matmuls). It's easy to port to bare metal and easy to reason
  about. There's a test (test_all.py) with known-good outputs.
- There's a training script (train.py) with custom-vocabulary support,
  so later we can train a model sized exactly to a board.
- There's community prior art for microcontrollers: stories260K at
  ~19-33 tok/s and stories15M at ~1.5-3 tok/s on an ESP32-S3.

Candidates and what they cost here:

stories260K: dim 64, 5 layers, 8 heads / 4 KV heads, context 512, vocab
512. About 280 KB at int8 (with group scales). KV cache: 2 x 5 x ctx x 32
values, so with context 256 that's 82 KB at int8 or 328 KB at fp32. About
0.26M MACs per token plus attention (~0.16M at position 256).
Fits: Tang via SDRAM; ULX3S entirely in EBR, tightly.
This is the first target.

stories15M: dim 288, 6 layers, vocab 32000, context 256. About 16 MB at
int8. The KV cache is 0.9 MB at int8. About 15M MACs per token, 60% of
them in the 288 x 32000 classifier.
Fits: ULX3S via SDRAM. It does not fit the Tang (8 MB, even at int4 with
KV cache and code).
Bandwidth ceiling on the ULX3S: about 16 MB per token at about 120 MB/s
effective, so about 7 tok/s at best.
This is the stretch target on the ULX3S.

A custom model trained with llama2.c train.py, e.g. dim 128, 6 layers,
vocab 4096: about 2-3M parameters, 2-3 MB at int8. Fits the Tang's SDRAM.
This is model/hardware co-design: pick dimensions that fit the vector
length, the cache and the bandwidth.

Rejected: SmolLM-135M, Qwen-0.5B, TinyLlama-1.1B (100 MB to 1 GB even
quantised). GPT-2 small (124M).
An interesting alternative for later: RWKV-style or state-space models.
Their state is constant-size, with no KV cache that grows with context,
which is attractive for small on-chip memories. There are no ready-made
models this small, so it would mean training our own.


## TensorFlow Lite Micro (LiteRT for Microcontrollers)

There is no ready-made LLM for TFLM, and no reference for a transformer
with a KV cache running on TFLM. TFLM's design (static arena, no dynamic
allocation, a limited op set, int8 reference kernels) doesn't match
autoregressive decoding out of the box. It can be made to work:

1. Export stories260K (PyTorch, llama2.c model.py) as a single-step
   decode graph with static shapes. Inputs: token, position (or its
   precomputed RoPE cos/sin), KV cache in. Outputs: logits, KV cache out.
   It's stateless, so no resource variables are needed.
2. Convert to an int8 .tflite in a container, with the same tooling style
   as ../handdetector/model.
3. Check op coverage in TFLM: GATHER, FULLY_CONNECTED, BATCH_MATMUL,
   SOFTMAX, RSQRT/MEAN (RMSNorm), MUL, ADD, LOGISTIC (SiLU),
   CONCATENATION / STRIDED_SLICE. Anything missing becomes a custom op,
   which is what handdetector already does with its own kernels.

Why it's still worth doing:
- TFLM int8 is integer-only. Our core has no FPU, so that is a real
  advantage over llama2.c's float parts.
- Custom TFLM kernels on our vector unit are a direct continuation of
  the handdetector work.
- Full-int8 quantization of a tiny transformer is fragile (RMSNorm and
  softmax are sensitive). Measuring how fragile, against the float
  reference, is an inference-optimization lesson in itself.

Recommendation: two tracks on the same model, with the same golden
output.
Track A is our own bare-metal C runtime derived from llama2.c runq.c. It
is the primary track: fastest to get running, and fully transparent.
Track B is TFLM int8 with custom kernels. It is the comparison track.
That matches the direction already planned in
../handdetector/docs/own-runtime-plan.md, where TFLM is the baseline and
our own runtime goes further.


## The numerics problem: we have no FPU

runq.c keeps RMSNorm, softmax, RoPE, SiLU and the int8 scales in fp32.
On RV32I those become soft-float calls of 50-200 cycles each, and expf
costs about 1000+ cycles. For stories260K, softmax alone needs about
40 x position expf per token. At position 256 that's on the order of
10-20M cycles, far more than the matmuls (about 1M cycles).

Options:
1. Integer-only inference: fixed-point RMSNorm with an integer rsqrt,
   LUT- or polynomial-based exp for softmax (as TFLM's int8 softmax and
   I-BERT do), RoPE from a precomputed fixed-point table, SiLU from a LUT.
   No hardware cost, pure "inference optimization", and it is what Track
   B does anyway.
2. A floating-point extension in hardware: F (with its own FP register
   file) or Zfinx (FP in the integer registers, cheaper). This is big
   Verilog work (adder, multiplier, divide/sqrt, rounding modes) and costs
   a few thousand LUTs: fine on the ULX3S, tight on the Tang.
3. Mixed: integer-only first, and a later experiment adds Zfinx and
   measures what it buys.
Recommendation: 3.


## Practical gaps in the lab to close first

- RAM: the bench has 64 KB. stories260K needs about 400 KB (int8
  weights, KV cache, code), so make the RAM size a parameter and give the
  linker script a bigger region.
- Simulation speed: one stories260K token is probably about 1-2M cycles
  on exp 08. Icarus does roughly 50-100K cycles/s, so 10-40 s per token.
  We need a Verilator build of the same testbench, about 50-100x faster.
  Verilator is already in the image.
- Model loading: the bench loads one hex image. Weights can be linked
  into the ELF as a .rodata blob (simplest), or loaded at a fixed address
  with a second $readmemh.
- Synthesis checks before the board arrives: add Yosys + nextpnr for
  ECP5 and Gowin to the toolchain (OSS CAD Suite in Docker) and a
  `make synth E=NN TARGET=ulx3s|tangnano20k` that reports LUTs, BRAMs,
  DSPs and estimated fmax. Resource use becomes a tracked metric next to
  cycles.
- The memory hierarchy (needed for both boards): an SDRAM controller
  plus I/D caches. In simulation the bench can model SDRAM latency first,
  so cache experiments are realistic before the hardware exists.


## Proposed experiments

1. Host golden: llama2.c run.c and runq.c on the host (container) with
   stories260K. Fixed prompt, greedy sampling (temperature 0), N tokens.
   Save the token ids and logits as the reference.
2. Bare-metal runq on QEMU rv32im (plus RVV later): same tokens as the
   host. Count instructions per token.
3. Integer-only runtime: replace the float parts. Measure the accuracy
   cost against the float logits (top-1 agreement, logit error), and
   check that the greedy story is identical or close.
4. On our core (exp 09 = 08 + big RAM, Verilator): tokens produced in
   RTL simulation, cycles per token, an estimate of tok/s at 50 MHz.
5. Optimise with the ISA: matmuls on RVV, custom ops where profiling
   points (e.g. a 4-lane int8 dot, fused requantize, exp LUT
   instruction), a faster vector unit.
6. Track B: stories260K as int8 TFLite, TFLM on the core, custom kernels,
   comparison with Track A.
7. Board prep: make synth for both targets. Then an SDRAM model + cache
   in the bench, and stories15M on a ULX3S-like configuration.

Each step gets a golden check, a mutation test for new RTL, and a line
in make compare.


## Agent-driven development, made explicit

The loop the lab already uses: a spec or reference (QEMU, Python, the host
C build) becomes a test program, verified against the reference first.
Then the RTL change, then the unit test, then a mutation test (inject
plausible bugs, the test must fail), then make compare (no regressions)
and a log entry. Adding make synth turns area and fmax into checks too,
so an agent can propose a hardware change and get cycles, correctness
and area back without a person in the loop.

# 12-pipe5-accel: exp 10 + memory-mapped matmul accelerator with N parallel dot4 lanes

Derived from: 10-pipe5-xops. The CPU (rtl/pipeline7.v, rtl/vu.v) is
unchanged. New: rtl/accel.v, its wiring in sim/tb.v, the driver and C
model in common/sw/rt/accel.h, and the programs acceltest and llm_accel.
Exp 11 is left free for the software-only baseline (unrolled dot4 loop).

What it is

The accelerator sits on the CPU's data bus, next to the bench's RAM and
UART, and does one thing: out[r] = sum_c act[c] * W[r][c] (int8 x int8 ->
int32), for a whole matrix, without the CPU. The CPU orchestrates it:
1. once at boot, it copies every weight matrix into the accelerator's
   weight banks (llm_accel_init);
2. per matmul, it writes the activation vector (16 or 43 words) and
   WBASE/ROWS/COLS, then starts it;
3. it polls BUSY;
4. it reads out[r] and requantizes it with mulsr, as in exp 10.

In DSP terms it's LANES FIR filters side by side. The activation vector
is the input line, broadcast to every lane, and each lane has its own
coefficient memory (weight bank) and accumulator. Lane k computes rows
k, k+LANES, k+2*LANES, ..., so a lane always finishes a whole row by
itself, and no partial sums need adding across lanes. Each weight is
used once per token (no reuse), so the limit is how many weight bytes
per cycle you can read. N lanes need N memories, each with its own port.
FPGA block RAM comes as many small blocks (18 kbit), so the banks are
cheap there.

Datapath: a two-stage pipeline, one weight word per lane per cycle, with
no bubbles between rows. S0 reads act[c] and bank[k][p], both synchronous
like a BRAM. S1 computes acc = (first word ? 0 : acc) + dot4(a, w) and,
at a row's last word, writes acc into the lane's slice of OUT. One START
keeps BUSY for exactly ceil(ROWS/LANES) * COLS/4 + 1 cycles.

Bus (register map in accel.h): CTRL/WBASE/ROWS/COLS/LANES/BANKW/BUSYC
at 0x1100_0000, ACT at 0x1100_0400, OUT at 0x1100_1000, the weight
banks at 0x1200_0000 + (k << 20). The bench's D port is split in tb.v,
which decodes the strobes by address and muxes the read data with a
registered select. Both sides answer one cycle after the strobe and then
hold the value.

Weight layout: the software puts row r of a matrix in bank r % LANES, at
word base + (r / LANES) * COLS/4. All lanes then read the same word
address, and the address only counts up. The whole model (36 matrices,
64,832 words without padding) fits in 264 KB of banks for every LANES
from 1 to 16. LANES is read from the device at run time, so one ELF runs
on every build.

Build variants: LANES (1, 2, 4, 8 or 16) is an RTL parameter. Run
make run E=12 LANES=4; that build goes to build/12-pipe5-accel-l4/. The
default, 8, uses build/12-pipe5-accel/ (rules.mk: EXP_TAG).

Host golden: on the host, accel.h's register accesses go to a C model of
the device with the same register-level behaviour, so the driver is the
same code on both. make llm-gen builds llm_host_a and checks that its
200 tokens are identical to llm_x's (they are). llm_accel uses llm_x's
golden, gen/expect_x.h.

Tests: acceltest (1000-1076 checks, depending on LANES) compares every
output row against a plain C dot product. It covers shapes around the
lane count (1, LANES-1, LANES, LANES+1 rows; 4 to 256 columns; the
512 x 64 classifier), edge values, matrices at the last words of the
banks, two resident matrices alternating, writes and starts while busy
(they must be ignored), and the exact BUSY time. It passes for LANES = 1,
2, 4, 8 and 16, and Icarus agrees with Verilator cycle for cycle
(3,241,890 cycles at 8 lanes).
Mutation check, all eight caught (acceltest at 8 lanes; failures out of
1036): a lane's byte 3 multiplied unsigned (969), accumulator not cleared
at a row start (1008), BUSY cleared one cycle early (15, via the exact
busy-time checks), the last partial row group dropped (63), OUT always
read from lane 0 (833), act writes accepted while busy (120), the bank
pointer skipping a word at each row end (822), the tb's read-mux select
unregistered (the CPU hangs in its BUSY poll; TIMEOUT).

Results (Verilator, prompt "Once upon a time", cycles/token, every hash
matches the host golden):
32 positions: llm_x 912K (exp 10); llm_accel 450K with 1 lane, 418K
with 2, 401K with 4, 393K with 8, 389K with 16.
128 positions: llm_x 1.20M (exp 10); llm_accel 741K with 1 lane, 684K
with 8, 680K with 16. That's 1.76x faster than llm_x at 8 lanes.
The one-time weight upload takes 0.78-1.05M cycles (the CPU copying
65K words), outside the per-token numbers.

What the numbers say:
- Even ONE lane halves the token time at 32 positions (912K -> 450K).
  The win isn't parallelism but removing the CPU's loop overhead. In
  exp 10 the dot4 loop spent 8 cycles per dot4 (address arithmetic,
  counter, branch, a load-use stall). The lane spends 1.
- Lanes then barely matter. Matmul at 32 positions: 18.5M cycles on the
  CPU (llm_x), 3.73M with 1 lane, 1.92M with 8, 1.79M with 16. Of the
  1.92M at 8 lanes, the accelerator is busy for only 263K. The rest is
  the CPU feeding it: writing the activation words, polling, and reading
  and requantizing 3,512 output rows per token.
- Busy time checks out: 2,075,776 cycles at 1 lane over 32 tokens is
  64,868 per token = the model's 64,832 dot4 + 36 starts (one drain
  cycle each).
- Amdahl's law: at 128 positions (8 lanes) the kernel counters are
  matmul 8%, attention 64%, quantize 15%, rmsnorm 6%, SwiGLU 3%, RoPE 1%.
  Attention grows with the position and is all CPU: p.v alone is about
  31% of the profile (one mulsr per element), plus q.k and exp.

Next levers:
- Move requantization into the lanes (M, E per row stored with the
  weights), so OUT is already the Q16 value. Better still, add
  quantization to int8 and DMA, so the CPU doesn't touch the 3.5K rows.
- Attention on the accelerator: q.k is a matmul against the KV cache and
  p.v a weighted sum. The KV cache would move into banks.
- Overlap: q, k and v are independent matmuls, so the CPU could
  requantize one while the next runs.
- FPGA: synthesize accel.v to check the resource estimate. Per lane,
  that's four 8x8 multipliers, a 32-bit adder and a weight bank of
  264/LANES KB. 264 KB fits the ULX3S 85F's ~468 KB of EBR, but not the
  Tang Nano 20K's ~103 KB, where the weights would be in SDRAM and
  extra lanes buy nothing.

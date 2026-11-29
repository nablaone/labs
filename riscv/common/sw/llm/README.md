# llm: integer-only llama2.c inference (stories260K)

A bare-metal port of Karpathy's llama2.c forward pass with no floating
point anywhere, for our FPU-less RV32 cores. The same C source builds for
the host and for RISC-V. Integer arithmetic is deterministic, so the host
build is the bit-exact golden for QEMU and the RTL.

Model: stories260K (MIT, huggingface karpathy/tinyllamas). dim 64, 5
layers, 8 heads / 4 KV heads, hidden 172, vocab 512, trained context
512. A Llama 2 architecture: RMSNorm, RoPE, SwiGLU, grouped-query
attention.

Flow (make llm-gen, in the container):

  models/stories260K.bin ──► tools/export.py export ──► gen/model.{h,c}
                                                         int8 weights + tables
  tools/export.py ref (numpy float32, == run.c) ──► build/llm/ref.tokens
  llm_host (this runtime, host gcc) ──► int.tokens, forced.argmax
  tools/export.py compare ──► teacher-forced top-1 agreement, divergence
  llm_host expect ──► gen/expect.h (LLM_STEPS, token hash for target runs)

The numpy reference reproduces llama2.c run.c's text exactly (checked over
120 positions against the vendored vendor/llama2.c/run.c).

Number formats (llm.c):
Q16 is int32 with 16 fractional bits. It holds the residual stream, the
norm outputs, q/k/v before quantization, attention scores and
probabilities.
Activations going into a matmul are int8 with a power-of-two scale:
real = a * 2^s / 2^16. s comes from the bit length of the vector's max,
so there is no division. It wastes up to 1 bit of precision, which is a
deliberate first choice.
Weights are int8 per output row, symmetric. The row scale is
s = M * 2^-E, with M a 31-bit multiplier (as TFLM's QuantizeMultiplier).
Matmul: out_Q16[r] = (sum a[c]*W[r][c]) * M[r] >> (E[r] - s), an int64
product.
RMSNorm: sum of squares in int64, a bitwise integer sqrt, one 64-bit
reciprocal per norm, then multiplies.
RoPE: a precomputed Q30 cos/sin table for LLM_CTX positions.
Softmax: e^x as 2^(x*log2 e), with a 257-entry 2^-f table plus linear
interpolation, then one reciprocal per head.
SiLU: x * sigmoid(x), with sigmoid from a 257-entry table on [-8, 8].
KV cache: int8 per (layer, position, KV head), with a power-of-two shift.
LLM_CTX = 256 positions (5 x 256 x 2 x 32 bytes, plus shifts).

The prompt is encoded on the host (BPE, llama2.c encode()) and stored in
gen/model.c. The target only decodes.

Accuracy against the float reference, 200 positions, prompt "Once upon a
time": teacher-forced top-1 agreement 96.5% (193/200). Free-running, the
text is identical for the first 61 tokens, then becomes a different but
still coherent story.

Footprint (RV32, -Os): 303 KB text+rodata (about 259 KB of it int8
weights) and 98 KB bss (KV cache and state), so about 400 KB. That is
inside the ULX3S 85F's 468 KB of EBR, with little room left.

The target driver (main.c) generates LLM_STEPS positions greedily,
prints the story, compares an FNV-1a hash of the token ids with
gen/expect.h (PASS/FAIL), and prints cycles per token plus a per-kernel
profile (rdcycle around matmul, attention, rmsnorm, rope, the FFN
nonlinearity, quantize).

Host driver: host/host_main.c (gen / forced / expect).

## Interactive: common/sw/llm_chat

chat.c includes this runtime and adds a loop: read a line from the UART,
encode it on the target with llm_encode() (llama2.c's BPE, byte-wise
lookups, merge priority from SCORE_RANK, the dense rank of the float
scores), stream the story, and print cycles per token. It builds for
the host with stdio too.

The UART is 16550-compatible, like QEMU virt: RBR/THR at 0x10000000, and
LSR at 0x10000005 (bit 0 = data ready). The Harvard bench (soc_h.v)
answers RBR reads from the simulator's stdin with $fgetc (blocking; EOF
reads as 0x04). QEMU's UART is its stdio.

  make chat                    host build, instant
  make qemu E=09 P=llm_chat    QEMU (Ctrl-D quits; when piping, end with \004,
                               because a real UART has no EOF)
  make chat E=09               our RTL core under Verilator, about 3.3M
                               cycles/token, roughly 1.3 s per token of
                               simulation

make llm-gen checks the C encoder against the Python one on a few
prompts (letters, punctuation, digits). Both match.

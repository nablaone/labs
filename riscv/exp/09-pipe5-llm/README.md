# 09-pipe5-llm: the 08 core running an LLM (stories260K, integer-only)

Derived from: 08-pipe5-rvv. The core is unchanged (5-stage pipeline +
Zmmul + mac + RVV). The bench gets 1 MB of RAM (EXP_RAM_KB := 1024) and
Verilator as the default simulator (EXP_SIM := verilator).

The program is common/sw/llm, Karpathy's llama2.c forward pass rewritten
to be integer-only (int8 matmuls, Q16 fixed point, table-based exp and
sigmoid, integer sqrt). It is plain C for now, with no vector or custom
kernels. See common/sw/llm/README.md. Run make llm-gen once first (it
fetches the model, exports it and writes the host golden).

Results (make run E=09 P=llm, 32 positions, prompt "Once upon a time"):
Story: "Once upon a time, there was a little girl named Lily. She loved to
play outside in the park. One". The token hash matches the host golden
bit for bit (and QEMU's).
105.4M cycles, 3.29M cycles per token on average, CPI 1.05, 87% of
branches predicted.
That's about 15 tok/s at 50 MHz and 30 tok/s at 100 MHz.
Profile (rdcycle around each kernel):
matmul 76.3M cycles, 72%. About 260K MACs per token at about 9 cycles
per MAC in plain C.
attention 18.3M, 17%. It grows linearly with position; at 32 positions
it is still short.
quantize 8.1M, 7%.
rmsnorm 1.3M, ffn nonlinearity 1.4M and rope 0.4M: about 3% together.
Footprint: about 400 KB (303 KB text+rodata, 98 KB bss), within the
ULX3S 85F's 468 KB EBR.

Simulation: Verilator does about 2.6M cycles/s (40 s for this run).
Icarus would need about 30 minutes. Verilator and Icarus agree cycle for
cycle. The bench's counter differed by one at first: Verilator runs
"reset_n <= 1" in an initial block as a blocking assignment. Fixed in
soc_h.v with a clocked reset register.

Interactive (common/sw/llm_chat, make chat E=09): the prompt "Lily",
128 positions, gives the same story as QEMU and the host, at 4.7M
cycles/token (attention grows with position), 602M cycles in total.

Next: the matmul is 72% of the time, so the RVV dot kernel (3.5 cycles
per MAC in dot8_rvv) should come first, worth about 2x. Then custom
opcodes for attention and quantize. The nonlinear ops (exp, sigmoid,
rsqrt) are only a few percent at this context length, but they grow
with position (exp is per score).

Note (2026-11-29, exp 10): the int8 arrays in common/sw/llm became word
aligned (dot4 loads 4 bytes). That moved this experiment's llm run from
105,472,675 to 105,515,028 cycles (+0.04%), with the same token hash.
It is the same code with a different data layout and slightly different
instruction selection for the aligned buffers.

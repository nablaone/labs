# Experiment 09: the core of 08 (5-stage pipeline + Zmmul + mac + RVV),
# unchanged, with 1 MB of RAM, running the integer-only LLM (stories260K).
# Paths are relative to this experiment's directory.
EXP_RTL   := rtl/pipeline7.v rtl/vu.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH
EXP_BENCH := common/sim/soc_h.v common/sim/prof.v
EXP_RAM_KB := 1024
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
# llm needs "make llm-gen" first (model export + host golden).
EXP_PROGS := hello vtest dot8_rvv llm
EXP_MARCH := rv32i_zmmul_zicsr_zve32x
EXP_QEMU_CPU := rv32,v=true,vlen=128,elen=32
# The LLM run is ~60M+ cycles: Verilator by default (SIM=icarus to override).
EXP_SIM := verilator
# 32 LLM positions at ~6-7M cycles each
EXP_SIMARGS := +maxcycles=1000000000

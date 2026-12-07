# Experiment 13: 10 + int4 dot products dot4w4l, dot4w4h (int8 x int4)
# and dot8w4a4 (int4 x int4), common/sw/rt/xops4.h. Paths are relative
# to this directory.
EXP_RTL   := rtl/pipeline7.v rtl/vu.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH
EXP_BENCH := common/sim/soc_h.v common/sim/prof.v
EXP_RAM_KB := 1024
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
# llm_x = exp 10's build; llm_w4 = int4 weights (W4A8, dot4w4l/h),
# llm_w4a4 = int4 weights and activations in the matmuls (dot8w4a4).
# They need "make llm-gen" first.
EXP_PROGS := hello mactest xtest x4test llm_x llm_w4 llm_w4a4
EXP_MARCH := rv32i_zmmul_zicsr_zve32x
EXP_QEMU_CPU := rv32,v=true,vlen=128,elen=32
EXP_SIM := verilator
EXP_SIMARGS := +maxcycles=1000000000

# Experiment 10: 09 + inference opcodes dot4 and mulsr (common/sw/rt/xops.h),
# chosen from the exp 09 profile. Paths are relative to this directory.
EXP_RTL   := rtl/pipeline7.v rtl/vu.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH
EXP_BENCH := common/sim/soc_h.v common/sim/prof.v
EXP_RAM_KB := 1024
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
# llm = exp 09's code, llm_sw = + software shift fix (same golden),
# llm_x = + dot4/mulsr (gen/expect_x.h). They need "make llm-gen" first.
EXP_PROGS := hello mactest vtest xtest llm llm_sw llm_x
EXP_MARCH := rv32i_zmmul_zicsr_zve32x
EXP_QEMU_CPU := rv32,v=true,vlen=128,elen=32
EXP_SIM := verilator
EXP_SIMARGS := +maxcycles=1000000000

# Experiment 12: exp 10's core (dot4, mulsr, unchanged) plus a memory-mapped
# matmul accelerator with LANES parallel dot4 lanes (rtl/accel.v,
# common/sw/rt/accel.h). Paths are relative to this directory.
#
# LANES (power of two, 1..16) is a build parameter of the RTL:
#   make run E=12 P=llm_accel LANES=4
# Each value gets its own build directory (build/12-pipe5-accel-l4/); the
# default, 8, builds in build/12-pipe5-accel/. The programs read LANES from
# the accelerator at run time, so the same ELF runs on every variant.
LANES ?= 8
EXP_TAG := $(if $(filter 8,$(LANES)),,-l$(LANES))
EXP_RTL   := rtl/pipeline7.v rtl/vu.v rtl/accel.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH -DACCEL_LANES=$(LANES)
EXP_BENCH := common/sim/soc_h.v common/sim/prof.v
EXP_RAM_KB := 1024
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
# llm_x = exp 10's opcodes on the CPU only, llm_accel = the same with the
# matmuls on the accelerator (same golden, gen/expect_x.h). Both need
# "make llm-gen" first.
EXP_PROGS := hello mactest xtest acceltest llm_x llm_accel
EXP_MARCH := rv32i_zmmul_zicsr_zve32x
EXP_QEMU_CPU := rv32,v=true,vlen=128,elen=32
EXP_SIM := verilator
EXP_SIMARGS := +maxcycles=1000000000

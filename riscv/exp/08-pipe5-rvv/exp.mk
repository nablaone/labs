# Experiment 08: 07 (5-stage pipeline + Zmmul + mac) + RVV vector unit
# (vu.v from 05: VLEN=128, element-serial). Paths relative to this directory.
EXP_RTL   := rtl/pipeline7.v rtl/vu.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH
EXP_BENCH := common/sim/soc_h.v
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
EXP_PROGS := hello multest mactest vtest dot8 dot8_mac dot8_rvv dot8_vmacc
EXP_MARCH := rv32i_zmmul_zicsr_zve32x
EXP_QEMU_CPU := rv32,v=true,vlen=128,elen=32

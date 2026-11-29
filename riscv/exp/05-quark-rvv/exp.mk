# Experiment 05: 04 (Quark + Zmmul + mac) + a minimal RVV vector unit
# (Zve32x subset, VLEN=128, element-serial). Paths are relative to this
# experiment's directory.
EXP_RTL   := rtl/femtorv32_quark.v rtl/vu.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
EXP_PROGS := hello multest mactest vtest dot8 dot8_mac dot8_rvv dot8_vmacc
EXP_MARCH := rv32i_zmmul_zicsr_zve32x
# QEMU reference: make qemu E=05 P=vtest (mac programs won't run there)
EXP_QEMU_CPU := rv32,v=true,vlen=128,elen=32

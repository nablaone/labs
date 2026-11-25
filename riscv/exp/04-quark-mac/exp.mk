# Experiment 04: 03 (Quark + Zmmul) + custom 'mac rd, rs1, rs2' (rd += rs1*rs2).
# Paths are relative to this experiment's directory.
EXP_RTL   := rtl/femtorv32_quark.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
# dot8 = plain C (mul + add), dot8_mac = same benchmark with the mac kernel.
EXP_PROGS := hello multest mactest dot8 dot8_mac
EXP_MARCH := rv32i_zmmul

# Experiment 07: 06 (5-stage pipeline) + Zmmul + custom mac (rd += rs1*rs2).
# Paths are relative to this experiment's directory.
EXP_RTL   := rtl/pipeline7.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH
EXP_BENCH := common/sim/soc_h.v
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
EXP_PROGS := hello multest mactest dot8 dot8_mac
EXP_MARCH := rv32i_zmmul

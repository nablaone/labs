# Experiment 06: Bruno Levy's 5-stage pipeline (pipeline7.v), RV32I baseline.
# Paths are relative to this experiment's directory.
EXP_RTL   := rtl/pipeline7.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH
EXP_BENCH := common/sim/soc_h.v
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
EXP_PROGS := hello dot8
EXP_MARCH := rv32i

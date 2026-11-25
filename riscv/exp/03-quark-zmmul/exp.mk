# Experiment 03: FemtoRV32 Quark + Zmmul (mul, mulh, mulhsu, mulhu).
# Paths are relative to this experiment's directory.
EXP_RTL   := rtl/femtorv32_quark.v
EXP_TB    := sim/tb.v
EXP_DEFS  := -DBENCH
# Programs: looked up in this experiment's sw/<name>/ first, then common/sw/<name>/.
EXP_PROGS := hello multest dot8
# The compiler now emits 'mul' for every a*b instead of calling __mulsi3.
EXP_MARCH := rv32i_zmmul

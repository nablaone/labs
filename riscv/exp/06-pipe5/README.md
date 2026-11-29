# 06-pipe5: Bruno Levy's 5-stage pipeline (pipeline7.v), RV32I baseline

Derived from: vendor/learn-fpga-pipeline/pipeline7.v (learn-fpga commit
f5ada24, FemtoRV/TUTORIALS/FROM_BLINKER_TO_RISCV, "episode II:
pipelining", step 7). Changes are marked [exp06]. There is no ISA change.

The core: F, D, E, M, W, with register forwarding from M and W into E, a
1-cycle stall on load-use, and static branch prediction in D (backward
taken, forward not taken; JAL resolved in D). Mispredicts and JALR are
resolved in E, costing 2 cycles. rdcycle comes through CSRRS.

Adaptation to the lab:
Harvard bench, common/sim/soc_h.v: one RAM, two ports, with the same
memory map and devices as soc.v. The I port is read in F, and the
bench's registered i_rdata is FD_instr. The D port is accessed in M, and
load data arrives registered in W. This is the original BRAM timing.
The IO page and the SOC module are removed, and RESET_ADDR is a
parameter.
Under Icarus the pipeline registers and the register file have to be
reset/initialised. The tutorial ran under Verilator, which zero-fills
everything.
Bug fix: MW_CSRresult was assigned with '=' in a clocked block, a race
with the register-file write that reads it on the same edge. It now
uses '<='.

The testbench prints the pipeline's own CPI and branch-prediction
accuracy at the end.

Results (make run E=06):
hello passes in 459 cycles (Quark: 1177), CPI 1.45.
dot8 (RV32I, __mulsi3): dot256 31910 cycles, 124.6 per MAC (Quark 01:
418, so 3.35x). dense16x64 128648 cycles, 125.6 per MAC. CPI 1.10,
branches predicted 89%.

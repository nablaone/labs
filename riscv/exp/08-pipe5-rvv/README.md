# 08-pipe5-rvv: 07 + the RVV vector unit

Derived from: 07-pipe5-mac, plus rtl/vu.v from 05-quark-rvv (unchanged
except for a new 'idle' output). Changes are marked [exp08].

Integration into the pipeline:

  ... F   D   E=vector  [ M=bubble  W=bubble ] ...
                │ start (instr, forwarded x[rs1])
                ▼
         vector unit ── owns the D port while not idle
                │ done (+ scalar result for vsetvli / vmv.x.s)
                ▼
  the instruction moves on to M and W like any ALU op

A vector instruction in E starts the unit and freezes F, D and E until
done. M and W get bubbles, so older instructions drain. The unit's first
bus cycle comes 2 cycles after start, by which time M is a bubble, so it
has the D port to itself (port mux: !vu_idle).
x[rs1] is the forwarded E_rs1, so vsetvli right after li t0, n works.
On done: E_result is the unit's scalar result, and rd is zeroed in
EM_instr when there's no scalar result. Without that, writesRd would
treat a vector store's vs3 field as rd and overwrite x1 and friends.
The new illegal pin has a tb watcher.

Tests: vtest (233 checks) passes inside the pipeline. Mutation check:
giving the unit the unforwarded rs1 makes vtest fail 4. No rd zeroing
crashes (TIMEOUT). No M bubbles while busy crashes vtest (the vector
instruction is replayed into M with a stale scalar result), but
dot8_rvv still passes, which is exactly why there is a unit test.

Results (make run E=08), cycles per MAC:
dot8_rvv (vwmul + vwredsum): dot256 887 cycles, 3.46 (Quark 05: 3.88,
1.12x). dense16x64 3928 cycles, 3.84.
dot8_vmacc (vsext + vmacc): dot256 1299 cycles, 5.07. dense 6440 cycles,
6.29.
dot8 with mul is 8.05, as in 07.

Why the pipeline barely helps the vector kernels: the element-serial
vector unit is the bottleneck (about 3 cycles per element), and the
pipeline only speeds up the few scalar instructions around it (Amdahl).
The next gains have to come from inside the vector unit: 4 x e8 lanes per
clock, loads at 1 word per cycle, chaining. Or from letting the scalar
pipeline run on while the unit works (decoupled vector issue).

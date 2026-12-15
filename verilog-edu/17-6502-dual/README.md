# 17-6502-dual: two 6502 cores on one bus

Two 6502 cores, the video DMA and the flash cache, all on the Wishbone bus from
lessons 14-16. Running two cores raises four questions, and each has a piece
of hardware or firmware here:

1. **Who am I?** Both cores start at the same reset vector, so each core has a
   core-ID register, and core 1 waits in reset until core 0 lets it go.
2. **Where are my zero page and stack?** On a 6502 they are at fixed
   addresses, so each core gets **private memory** for `$0000-$01FF`.
3. **Who gets the bus?** A three-master arbiter: the video first, the cores in
   turn.
4. **What happens when both change the same byte?** A race. The firmware shows
   it, then fixes it twice: with an atomic instruction and with a spinlock.

```
make            # assemble the firmware (if cc65 is installed), build, run, check (~2 min)
make wave
make lint
```

```
HELLO FROM THE DUAL 6502 SOC
CORE 1 RELEASED
NO LOCK:  $00D3 OF $0190
INC:      $C8 OF $C8
SPINLOCK: $0190 OF $0190
VIDEO: CORE 0 DREW THE BORDER, CORE 1 THE X
PRESS A KEY:
GOT A
BYE

1805873 clocks; core 0: 110738 instructions, core 1: 78556
bus: core 0 62%, core 1 26%, video 2%, idle 8%; waiting for the bus: core 0 265857, core 1 727852 clocks
private memory (zero page, stack): core 0 56184, core 1 36196 accesses - none of them on the bus
locked read-modify-writes: 4339; another master had to wait 15749 clocks
counters: no lock 211 (lost 189 of 400), INC 200 of 200, spinlock 400 of 400
...
PASS
```

## What changed from 16

| | 16-6502-cache | 17-6502-dual |
|---|---|---|
| Cores | one | two, same CPU, `CORE_ID` 0 and 1; new instruction `CID` |
| Zero page and stack | in shared RAM | private to each core (512 bytes inside the core) |
| Arbiter | 2 masters, fixed priority | 3 masters: video first, then round-robin between the cores |
| New slave | | `$D600` system control: releases core 1 |
| Firmware | one program | one program, two roles: it branches on the core ID |

| Dir / file | What it is |
|---|---|
| `cpu/cpu6502.v` | The 6502 from 16, plus one new instruction: `CID` (opcode `$02`), A = core ID |
| `cpu/cpu6502_wb.v` | One **core**: the 6502, its private memory, its core ID, the Wishbone master |
| `bus/wb_arbiter.v` | Three masters; round-robin between the cores |
| `sysctl/wb_sysctl.v` | `$D600`: bit 1 lets core 1 run |
| `firmware/firmware.s` | Boot, the four phases, the spinlock |
| the rest | As in 16 |

## 1. Who am I: core ID and a held-back second core

Both cores are the same circuit running the same program from flash. Each
core is built with its own number (the `CORE_ID` parameter of `cpu6502_wb`),
and one instruction reads it.

**`CID`** (opcode `$02`): A = core ID, setting N and Z, in 2
cycles, exactly like `TXA`. The 6502 has no such instruction, so this SoC's
6502 gets a new one. `$02` is undocumented on the NMOS 6502 (it jams the chip),
so no existing program uses it. Inside the CPU it is three small additions:

```verilog
8'h02: decode = {M_IMP, O_CID};                                    // decode table: a new row
(din_sel == D_ID) ? core_id : ...                                  // register input mux: a new source
O_CID: begin din_sel = D_ID; load_a = 1'b1; p_mask = NZ; end       // execute: like TXA
```

`core_id` is an input port of the CPU, tied to a constant by the core wrapper.
RISC-V cores receive their `mhartid` the same way: hart-ID inputs fixed when
the chip is put together. ca65 has no name for `$02`, so the firmware uses a
macro:

```
.macro  cid
        .byte $02
.endmacro

reset:  ...
        cid             ; A = core ID; Z set on core 0
        beq core0
        jmp core1
```

The other common way is a **memory-mapped register**: the RP2040 has no such
instruction, and its cores read their number from `SIO_CPUID`, an address in
each core's private I/O. That needs no CPU change, only an address decoder,
but costs a load (3 bytes, 4 cycles here instead of 1 byte, 2 cycles).

| | Instruction | Memory-mapped register |
|---|---|---|
| Real CPUs | RISC-V `csrr a0, mhartid`; ARM `MRC` (MPIDR); x86 `CPUID` | RP2040 `SIO_CPUID` |
| Needs | a CPU change (decode, a mux input) | an address decoder outside the CPU |

Core 1 is held in reset (`rst || !core1_run`) until core 0 has set up
everything the two will share: the UART, the screen, the shared variables.
Then core 0 writes `%10` to `SYS_CORES` and core 1 starts. Multicore chips
boot this way: the RP2040's second core waits in its boot ROM until the first
one sends it a start address.

## 2. Private memory: zero page and stack

A 6502 has its zero page at `$0000-$00FF` and its stack at `$0100-$01FF`, with
no way to move them. Two cores on one RAM would overwrite each other's return
addresses (the planted bug `shared-zp` crashes).

So each core has 512 bytes of its own memory for that range. The core answers
those accesses itself, with the same timing as a bus slave, and never raises
CYC:

```verilog
wire is_local = (addr < 16'h0200);
assign wb_cyc_o = !rst && !gap && !is_local;
assign rdy      = is_local ? lack : wb_ack_i;
```

This is **tightly coupled memory** (TCM): memory wired to one core and not
shared. It brings a bonus: zero page and stack are the 6502's busiest memory
(about 92,000 accesses in this run), and none of them use the shared bus.

The firmware's rule follows from this: **zero page = private, RAM from `$0200`
= shared.** Shared variables are at fixed addresses (`lock = $0400`, the
counters at `$0404-$0409`), so the testbench can read them.

## 3. Sharing the bus: round-robin

```verilog
if (keep)                  pick = owner;      // the owner holds CYC: keep it
else if (m0_cyc)           pick = 2'd0;       // video: deadline
else if (m1_cyc && m2_cyc) pick = last_cpu ? 2'd1 : 2'd2;   // both cores: the other one's turn
else if (m2_cyc)           pick = 2'd2;
else                       pick = 2'd1;
```

With fixed priority, core 0 would win every tie. Round-robin remembers which
core had the bus last and gives the next tie to the other one. Here the gap
after every access would already let the loser in, but a third core, or a
core in a locked RMW loop, would starve without it.

The numbers show the cost of sharing. Core 0 waited 266,000 clocks for the
bus, and core 1 727,000. The bus is busy 92 % of the time: two 6502s on one
bus don't run twice as fast as one.

Core 1 takes 26 % of the bus even though it is mostly idle, because it
**polls** the shared `go` flag in a loop. Every poll is a bus read, and busy
waiting on shared memory takes bandwidth away from the core doing real work.
Real chips avoid it in one of three ways:

- the waiting core sleeps until an interrupt (RP2040: `WFE`, wait for event);
- it spins inside its own cache;
- the hardware provides a mailbox with an interrupt.

## 4. Races, atomic instructions, and a spinlock

Core 0 runs three phases on both cores at once. In each one, both cores add to
a shared counter:

| Phase | Each core does | Result |
|---|---|---|
| 1 | 200 x `LDA cnt / CLC / ADC #1 / STA cnt` (16-bit) | **211 of 400**: 189 increments lost |
| 2 | 100 x `INC cnt` | 200 of 200 |
| 3 | 200 x the phase-1 code inside a spinlock | 400 of 400 |

**Phase 1: the race.** Core 0 loads 5. Before it stores 6, core 1 also loads 5
and also stores 6. Two increments, but the counter went up by one. Nearly half
of the increments were lost, because the two cores really do interleave at
bus-cycle level.

**Phase 2: an atomic instruction.** `INC cnt` is also read, add, write, but the
CPU's `lock` output keeps CYC high from the read to the last write (lesson 15),
so the other core can't get in between. Nothing is lost. That only works for a
single byte, and only for the operations the 6502 has as RMW instructions.

**Phase 3: a lock.** For anything longer, the cores agree that only the one
holding the lock may enter. The lock is built from one atomic instruction:

```
take:   lsr lock        ; atomic: carry = old bit 0 (1 = it was free); the byte becomes 0 (taken)
        bcc take        ; it was taken: try again
        rts
give:   lda #1
        sta lock        ; free again
        rts
```

`LSR` on memory is a locked read-modify-write, so it works as a
**test-and-clear**. If both cores execute it at the same time, one of them is
first on the bus. That one sees carry = 1, and the other sees carry = 0 and
spins. Other CPUs have the same building block under different names:
test-and-set, compare-and-swap, or RISC-V's `amoswap` and `lr`/`sc`.

**Phase 4** uses the lock in real code. Both cores draw at once, core 0 the
border and core 1 the X, and the screen is shared memory: setting a pixel is
`LDA (dst),Y / ORA mask / STA (dst),Y`. That is a race when both cores change
the same byte, which happens where the X meets the border. So `plot` takes the
lock around those two instructions.

### A broken lock can pass every test

This version of `take` is wrong:

```
take:   lda lock        ; test ...
        beq take
        lda #0
        sta lock        ; ... then set: two separate bus accesses
```

Both cores can read "free" before either writes "taken". Yet with this
firmware it passes: 400 of 400 (planted bug `bad-take`). The timing happens to
never open the window:

1. A core releases the lock.
2. The waiting core sees it free and takes it within a few bus cycles.
3. The releasing core needs about 17 cycles before it tries again, and by then
   the lock is taken.

A third core, a slower memory or one more instruction in the loop would break
it. **A lock is correct by construction** (built on an atomic operation), not
by testing.

## How the testbench checks it

Everything from 16 still runs (UART text, VGA timing, every screen pixel, the
flash cache's every byte, the bus protocol). New:

- **Atomicity for both cores**: while one core is inside a locked RMW, no
  other master may complete a transfer.
- **The counters**, read straight from RAM: unlocked must be below 400 (if
  nothing was lost, the test didn't test anything), `INC` exactly 200, the
  spinlock exactly 400. The firmware's printed values must match.
- **Core 1 must not run before it is released.**

| Planted bug | Caught by |
|---|---|
| `no-lock`: the core releases the bus inside RMW | atomicity check: the other core got in between |
| `shared-zp`: zero page and stack go to shared RAM | timeout: the cores crash into each other's stacks |
| `core1-free`: core 1 is not held in reset | "core 1 ran before it was released" |
| `cid-always-0`: the CPU gets core ID 0 on both cores | timeout: both cores run core 0's code |
| `bad-take`: test-then-set lock in firmware | **not caught**: see above |

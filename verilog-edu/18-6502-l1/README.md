# 18-6502-l1: a level-1 cache in each core

Lesson 17's two cores kept the bus busy 92 % of the time, mostly fetching code
from flash through the shared cache behind the bus. Here each core gets its own
**L1 cache** of 256 bytes. A hit is answered inside the core and never touches
the bus. The shared flash cache from lesson 16 becomes the **level 2**, and it
grows to 1 KB. That second change turned out to be necessary, and why is
the most interesting part of the lesson.

```
make            # the SoC with L1 caches (under 1.5 min)
make nol1       # the same SoC and firmware without them (as in lesson 17)
make wave
make lint
```

```
                        make nol1           make
bus busy                 90 %                27 %
the four phases     546,780 clocks      366,116 clocks    1.5x faster
  race                   24,264              14,110
  INC                     5,626               3,672
  spinlock               75,558              39,816
  draw                  441,332             308,518
L1 core 0                   -        47,169 hits, 2,175 misses
L1 core 1                   -        10,457 hits,    35 misses
L2 (1 KB)      50,640 hits, 118 misses  17,648 hits, 117 misses
unlocked counter       211 of 400          399 of 400
```

The firmware is lesson 17's, unchanged. The run is the same length either way
(about 1.38 M clocks), because the UART output sets the pace. The phases are
where the cores actually work, so they are where the difference shows.

## What changed from 17

| | 17-6502-dual | 18-6502-l1 |
|---|---|---|
| Core | 6502 + private RAM | + a 256-byte **L1** for the flash region |
| Flash cache behind the bus | 256 bytes | 1 KB (`LINE_BITS` parameter), now the **L2** |
| Testbench | | runs with `L1 = 0` too (`make nol1`); checks every L1 byte against the chip |

| File | What it is |
|---|---|
| `cpu/l1cache.v` | The L1: 32 lines of 8 bytes, direct-mapped, fills a line over the bus as one block cycle |
| `cpu/cpu6502_wb.v` | The core, now with three paths: private RAM, L1, bus |
| `cache/wb_cache.v` | The L2, now sized by a parameter |
| the rest | As in 17 |

## The hierarchy

```
core 0: 6502 --> private RAM (zero page, stack)
            \--> L1 256 B --hit: no bus--+
                     | miss: 8-byte line  |
core 1: 6502 --> ... |                    |
                     v                    |
                 shared bus --> L2 1 KB --+--miss--> SPI flash (burst)
```

| Access | Cost |
|---|---|
| Zero page, stack | 2 clocks, private memory: no bus |
| L1 hit | 2 clocks, inside the core: no bus |
| L1 miss, L2 hit | a line fill: 8 bus transfers in one block cycle, about 20 clocks |
| L1 miss, L2 miss | the L2 fetches the line from flash first: about 220 clocks more |

## What the L1 caches

The 6502 has one bus for code and data (a von Neumann machine), and it
doesn't say which kind each access is: `SYNC` marks the opcode fetch, but not
the operand bytes after it. So the L1 can't tell instructions apart. It
caches **every read from the flash region** (`$C000-$CFFF`, `$D800-$FFFF`),
which holds the code and the read-only constants (strings, tables):

```verilog
wire is_flash = (addr >= 16'hC000) && !(addr >= 16'hD000 && addr < 16'hD800);
wire is_l1    = (L1 != 0) && is_flash && !we;
```

Two rules are hidden in that line:

- **Read-only means no coherence problem.** Nothing writes the flash, so a
  copy in core 0's L1 and another in core 1's L1 can never disagree. Caching
  shared RAM is where the trouble starts; that is the next lesson.
- **I/O is never cached.** The hole `$D000-$D7FF` is excluded. If the UART's
  status register were cached, the CPU would read the same old "transmitter
  busy" for ever. The planted bug `l1-caches-io` does exactly that, and the
  testbench catches the L1 returning a stale copy of `$D205`.

The line fill is a Wishbone **block cycle**: the core holds CYC for all 8
transfers, as the video DMA does for its rows. The arbiter doesn't switch in
the middle, and the line arrives whole.

## The L2 must be bigger than the L1

The first version of this lesson kept the L2 at 256 bytes, the same shape as
the L1s. The L1s helped much less than expected. Core 0 had about 2,000 L1
misses in the spinlock and draw phases, and the L2 had almost exactly as many. Every L1 miss went
all the way to flash.

The reason is a **conflict**, the weak spot of direct mapping (lesson 16):

```
take          $E1A0..  line (bits 7-3) = 20
draw_border   $E2A0..  line (bits 7-3) = 20      256 bytes apart: the same line
```

`draw_border` calls `plot`, which calls `take` for every pixel. The two pieces
of code share L1 line 20 and evict each other on every call. Core 1's
`draw_x` sits elsewhere, and core 1 had 35 misses in the whole run.

An L1 conflict miss should be cheap: the L2 has the line. But an L2 with the
**same geometry** has the **same conflict**: the same index bits pick the same
line, and the two pieces of code evict each other there too. So every L1
conflict miss was also an L2 miss, and a 220-clock flash burst with the bus
held.

With a 1 KB L2 (128 lines), the line index is bits 9-3. Code 256 bytes apart
lands in different L2 lines and both stay. Core 0's L1 still misses 2,175
times, but those misses are now L2 hits:

| L2 | L2 misses | spinlock + draw phases |
|---|---|---|
| 256 B (same as L1) | 2,124 | about 795,000 clocks |
| 1 KB | 117 | 348,334 clocks |

That is why real L2 caches are always several times larger than the L1s they
serve, and often organised differently (more ways). The fix for the L1
conflict itself is a 2-way L1 (exercise 31) or moving the code. Here the
conflict is left in on purpose.

## The race got rarer, not fixed

Without L1s, the unlocked counter lost 189 of 400 increments. With them it
lost **1**. The code is the same and the bug is the same. But the cores now
run mostly from their own caches, so their accesses to the shared counter
line up less often. A race that loses one update in 400 is worse than one
that loses half: it slips past a quick test and fails in the field. The
testbench still requires the unlocked count to be below 400 (if it ever
reaches 400, no race happened and the test tested nothing).

## How the testbench checks it

Everything from 17 still runs: UART text, VGA, every screen pixel, the L2
against the chip, atomicity for both cores, the bus protocol, the counters,
core 1 held in reset. New:

- **Every byte from each L1 is compared with the flash chip.**
- With `L1 = 1`, the L1 must actually hit.
- Instructions are counted from the CPU's own side (`SYNC` and `RDY`). The bus
  now also carries line fills, which are not instructions. An early version
  of the testbench counted them, and got confused.
- The four phases are timed by core 0's writes of `go` = 1..4.

| Planted bug | Caught by |
|---|---|
| `l1-no-tag`: hit on a valid line whatever its tag | wrong byte from the L1 |
| `l1-fill-offset`: each byte of a fill stored one place off | wrong byte from the L1 |
| `l1-caches-io`: the I/O region is cached too | wrong byte from the L1: a stale UART status |

# 19-6502-coherence: caching shared memory

In lesson 18 each core's L1 cached only the flash, read-only memory where
copies can never disagree. Here the L1s cache the **shared RAM** too. Now two
cores can hold copies of the same byte, and when one of them writes, the other
copy is wrong. Keeping the copies consistent is **cache coherence**. It is the
central problem of every multicore CPU.

The protocol here is the simplest one that works: **write-through** plus
**snoop-invalidate**.

```
make            # the coherent SoC (under 1.5 min)
make nodcache   # the same with the L1s caching flash only (lesson 18)
make wave
make lint
```

```
NO LOCK:  $002C OF $0190
INC:      $C8 OF $C8
SPINLOCK: $0190 OF $0190
...
L1 (256 B per core, RAM + flash, coherent): core 0 30225 hits, 4782 misses; core 1 7323 hits, 1678 misses
coherence: snoop invalidations core 0 502, core 1 502; write-through updates core 0 861, core 1 502; 99 reads raced a write
phases (clocks): race 20858, INC 3680, spinlock 48624, draw 344036; all four 417198
counters: no lock 44 (lost 356 of 400), INC 200 of 200, spinlock 400 of 400
PASS
```

## What goes wrong without coherence

If each core caches RAM without coordination, everything lesson 17 built
breaks. Each line in this table is one of the planted bugs below:

| Shared thing | With a naive cache |
|---|---|
| Core 1 polls `go` | It reads `go = 0` once and keeps its copy. Core 0's write changes RAM, not core 1's cache, so core 1 **waits forever** |
| A core reads back what it just wrote | Without updating its own copy, it reads **its own old value** |
| `INC cnt`, `LSR lock` | Atomicity comes from holding the bus. A read served from the cache never touches the bus, so the read and the write are **no longer one indivisible step** |
| The UART status | A cached device register never changes. I/O must never be cached (lesson 18) |
| The screen | With a write-back cache the newest pixels would sit in the CPU's cache while the video DMA reads old ones from RAM. Write-through avoids this |

## The protocol: write-through + snoop-invalidate

Three rules (`cpu/l1cache.v`, `cpu/cpu6502_wb.v`):

**1. Write-through.** Every write goes to the bus and RAM, always. If the
writer's own cache holds the line, it updates its copy too. A write miss
doesn't fetch the line (no write-allocate). So RAM always holds the newest
value, and a DMA device reading RAM can never see stale data.

**2. Snoop-invalidate.** Each L1 watches the shared bus. When **another**
master's write completes, the L1 looks up that address in its own tags (a
second read port on the tag memory), and if it holds the line, it marks it
invalid:

```verilog
wire snoop = bus_wr_done && !wb_ack_i;                 // a write completes, and it isn't ours
...
wire [4:0] s_line = inv_adr[7:3];
wire       s_hit  = valid[s_line] && tags[s_line] == inv_adr[15:8];
if (inv && s_hit) valid[s_line] <= 1'b0;
```

The next read of that line misses and fetches the new value. In signal terms,
every write on the bus is broadcast, and every cache is a listener that
discards what it hears is out of date. On a shared bus this broadcast is free,
because everyone already sees every transfer. That is why snooping became the
classic multicore protocol.

**3. Atomic reads bypass the cache.** The read of a locked read-modify-write
(`INC`, `LSR` on memory) goes to the bus, never to the L1:

```verilog
wire is_l1 = ... && !we && !lock;
```

The bus is held from that read to the last write, so the value read is
memory's, and nobody can change it in between. The writes go through as
usual, and the other core snoops them.

The result: core 1's polling loop reads `go` from its own L1, at no bus cost,
for as long as `go` doesn't change. When core 0 writes `go`, core 1's copy is
invalidated, the next poll misses, and core 1 sees the new value. Busy waiting
moves off the bus and into the cache. This is how real multicore CPUs spin.

### Is "a read just before the write" stale?

When core 0 writes `go` at clock t, core 1 might read `go` from its cache at
clock t or t+1, before the snoop has invalidated the line. It gets the old
value. That isn't a coherence bug: the read and the write happened at almost
the same time, so the read simply counts as having happened **before** the
write. What matters is that the old value can't be read *after* the write is
visible. The testbench allows a read that differs from RAM only if RAM changed
in the last 4 clocks (it counts them: "99 reads raced a write"). Anything
older is a stale copy and fails the run.

## Caching shared data: when it pays and when it doesn't

The same hardware was measured with four memory layouts and caching policies:

| Configuration | Four phases (clocks) | Core 1 invalidations | Core 0 misses |
|---|---|---|---|
| L1 caches flash only (lesson 18, `make nodcache`) | 366,116 | 0 | 2,175 |
| + RAM cached, variables packed in one line | 436,506 | 1,638 | 7,522 |
| + each shared variable on its own line | 434,210 | 504 | 7,523 |
| + the screen uncached (**this lesson**) | **417,198** | 502 | 4,782 |

Caching the RAM made the work phases **slower** than caching the flash only.
Three effects explain it, and each is a classic.

**False sharing.** Coherence works on whole lines, not bytes. Packed into one
8-byte line, `lock`, `go`, `done` and two counters were all invalidated
together. Core 0 writing `done` threw away core 1's copy of `go`, which hadn't
changed. Giving each variable its own line cut core 1's invalidations from
1,638 to 504. Real code pads shared variables to the cache-line size (64 bytes
on today's CPUs) for exactly this reason.

**Ping-pong.** The counters in phases 1-3 are written by both cores all the
time. Every write invalidates the other core's copy, so its next read is a
whole 8-byte line fill (about 20 clocks), where an uncached read would cost 3.
For heavily shared, frequently written data, caching costs more than it saves.

**Pollution.** `plot` reads screen bytes. Cached, each read brings an 8-byte
line into a 256-byte L1, evicting code. The screen is written by the CPU and
read by the video DMA, so a copy in the L1 is useless. Marking `$A000-$BFFF`
**uncacheable** cut core 0's misses from 7,523 to 4,782. Real systems mark DMA
buffers and framebuffers the same way (uncached, or write-combining).

What caching shared data does win is shown in the polling: core 1 waited for
the bus 83,547 clocks with the flash-only L1 and 14,294 with the coherent one.
Data that is **read often and written rarely** (flags, tables, configuration)
is where a coherent cache shines. This firmware mostly hammers counters, which
is the worst case.

## The race got worse

The unlocked counter lost 189 of 400 increments with no L1 (lesson 17), 1
with the flash-only L1 (lesson 18), and **356** here. With the counter in
their caches, both cores read it at almost no cost, so their read-add-write
windows overlap almost every time. The same bug shows up at very different
rates depending on the memory system. Only the lock (or `INC`) makes it
correct, always.

## Beyond write-through

Write-through sends **every** write to the bus. Here that is fine, but with
fast cores the bus fills up with writes. Real CPUs use **write-back**: writes
stay in the cache, and the line is written to memory only when evicted. Then
memory can be out of date, so a snooping cache must also **supply** the data
when another core reads a line it has modified. The standard protocol keeps a
state per line:

| State | Meaning |
|---|---|
| **M**odified | only this cache has it, and it is newer than memory |
| **E**xclusive | only this cache has it, and it equals memory: can be written without telling anyone |
| **S**hared | other caches may have it too: a write must invalidate them first |
| **I**nvalid | not here |

That is **MESI**. Every x86 and ARM multicore uses it or a descendant
(MOESI, MESIF). Snooping a shared bus also stops scaling beyond a few cores;
bigger systems keep a **directory** of which cores hold which line. Our
write-through protocol is the two-state version: Valid and Invalid.

## How the testbench checks it

Everything from 18 still runs. New:

- **Coherence**: every byte an L1 returns from RAM must equal RAM, except a
  read that raced a write in the last 4 clocks.
- The counters: unlocked below 400, `INC` exactly 200, spinlock exactly 400,
  now with the counters in the caches.

| Planted bug | Caught by |
|---|---|
| `no-snoop`: caches don't watch the bus | stale copy: core 1 reads `go` = 0 long after core 0 wrote 1 |
| `no-write-update`: own writes don't update own copy | stale copy: a core reads its own old data |
| `locked-read-cached`: RMW reads served from the L1 | atomicity: another master got in between |
| `snoop-wrong-line`: the snoop looks up the wrong line | stale copy: core 1 still reads `go` = 1 after core 0 wrote 2, and hangs |

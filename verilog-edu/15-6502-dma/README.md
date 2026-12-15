# 15-6502-dma: two bus masters (CPU and video DMA) and an arbiter

Lesson 14 had one master, so its bus never had to be shared. Here a second
master joins: a **video unit** that fetches the picture from RAM by **DMA**
(direct memory access) and drives a VGA screen, while the CPU keeps running.
Two masters on one bus need an **arbiter**, and now Wishbone's `CYC` gets a
real job.

```
make            # assemble the firmware (if cc65 is installed), build, run, check (~45 s)
make wave       # the bus signals in Surfer: watch cpu_cyc, dma_cyc, gnt_*
make lint
```

```
HELLO FROM THE 6502 SOC
VIDEO: BORDER AND X ON SCREEN
PRESS A KEY:
GOT A
BYE

1352391 clocks, 89952 instructions (15.0 clocks each)
bus: CPU 76%, video 1%, idle 21%; CPU kept waiting by the video 18881 clocks
video DMA: 9560 bytes read; read-modify-writes: 785, of which 2 made the video wait
VGA: line 800 clocks (expect 800), frame 420000 clocks (expect 420000)
screen: 1432 picture pixels set, 0 pixels differ from RAM; saved to build/screen.pbm
...
PASS
```

`build/screen.pbm` is what a monitor would show: 640x480. The testbench rebuilt
it from the three VGA wires (hsync, vsync, pixel) and compared every pixel
with the picture in RAM.

## What changed from 14

| | 14-6502-soc | 15-6502-dma |
|---|---|---|
| Masters | the CPU | the CPU and the video DMA, behind `bus/wb_arbiter.v` |
| CPU's `CYC` | always high | high per access, low for one clock after each ACK; held across read-modify-write instructions |
| Screen | separate dual-port framebuffer memory | ordinary RAM; the video reads it over the bus |
| RAM | 40 KB, `$0000-$9FFF` | 48 KB, `$0000-$BFFF` (the firmware puts the screen at `$A000`) |
| Display | none (the testbench read the framebuffer port) | VGA 640x480 at 60 Hz: hsync, vsync, pixel |
| Clock | 1.8432 MHz | 25.175 MHz, the VGA pixel clock (UART divisor 14) |
| CPU | the 13 CPU + RDY | + a `lock` output |

| Dir / file | What it is |
|---|---|
| `cpu/cpu6502_wb.v` | The CPU as a master that releases the bus between accesses |
| `bus/wb_arbiter.v` | Picks one of two masters; routes ACK to that master only |
| `bus/wb_intercon.v` | Address decoder and return mux, as before |
| `video/wb_video.v` | VGA timing, a 2-row line buffer, the DMA master and a register slave at `$D400` |
| `ram/`, `flash/`, `uart/` | As in 14 |
| `tb.v` | The board plus a VGA monitor, bus probes and a Wishbone protocol checker |

## Memory map

| Address | |
|---|---|
| `$0000-$BFFF` | RAM (the picture: wherever `BASE` points; the firmware uses `$A000-$BF3F`) |
| `$C000-$CFFF` | Flash |
| `$D200` | UART (16550 registers) |
| `$D400` | Video registers |
| `$D800-$FFFF` | Flash, vectors at `$FFFA-$FFFF` |

Video registers:

| Offset | Name | |
|---|---|---|
| 0 | `CTRL` | bit 0: enable (takes effect at the top of the next frame, so the DMA always starts with row 0) |
| 1, 2 | `BASE` | address of the picture in RAM (low, high) |
| 3 | `STATUS` | bit 7: in vertical blank; bit 0: underrun (sticky, write 1 to clear) |
| 4 | `FRAME` | counts frames; the firmware waits for it to change |

## Sharing the bus

### CYC means "the bus is mine"

In Wishbone the owner keeps the bus for as long as it holds `CYC`. The
arbiter may give the bus to another master only when the owner drops it. In 14
the CPU never dropped `CYC`, which was harmless with nobody else there. With a
second master it would starve the video for ever (the planted bug `cpu-hogs`
below shows exactly that).

So the CPU now releases the bus after every access (`cpu/cpu6502_wb.v`):

```
clock      1       2       3       4       5       6
CYC,STB  ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\_______/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\_______
ACK      ________/‾‾‾‾‾‾‾\_______________/‾‾‾‾‾‾‾\_______
ADR      ===< A1           >......< A2           >.......
              ask    answer  gap   ask    answer  gap
```

```verilog
always @(posedge clk)
    gap <= !rst && wb_ack_i && !lock;          // the clock after an access
assign wb_cyc_o = !rst && !gap;
```

During the gap the CPU is already on its next access but frozen, because ACK
is low and so RDY is low. If the video wants the bus, the arbiter hands it over
in that clock.

The price is **three clocks per 6502 cycle instead of two**, even when nobody
else wants the bus. That is the 21 % "idle" in the statistics: the gaps.

### The arbiter: whoever has CYC keeps it; otherwise priority

```verilog
wire keep = owner ? m1_cyc : m0_cyc;                  // does the owner still hold CYC?
wire pick = keep ? owner : (m0_cyc ? 1'b0 : 1'b1);    // if not: video first, then CPU
```

It has two parts:

- **Keep**: an owner holding CYC is never interrupted. Without this rule the
  arbiter would hand the bus to the video in the middle of a CPU access: the
  request on the bus would change before its ACK, and a slave could act on it
  twice (the planted bug `arb-preempt`).
- **Priority**: when the bus is free, the video wins. It has a **deadline**:
  the next row must be in the line buffer before the beam gets there. The CPU
  only gets a little slower.

The rest is multiplexers. The picked master's ADR, WE, DAT and STB go onto the
shared bus, and the slave's ACK goes back **only to the picked master**. The
other master sees no ACK, so it waits.

The decision is combinational, so a free bus is handed over in the same clock.
It is safe: it depends only on the masters' CYC signals, which come straight
from registers.

### The video: a burst per row

A picture row is 40 bytes. The video fetches it as one **block cycle**: CYC
stays high for all 40 transfers, so the arbiter can't switch in the middle,
and each byte takes two clocks (no gap needed inside a block):

```
dma CYC  ____/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾ ... ‾‾‾‾‾‾‾‾‾‾‾\____
dma ADR      < A000 >< A001 >< A002 > ... < A027  >
ACK      _________/‾\_____/‾\_____/‾\ ... _____/‾\_____
cpu CYC  ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾ ... ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾  CPU waits 80 clocks
```

The CPU waits up to 80 clocks once every two screen lines (1600 clocks). This
is **cycle stealing**: the CPU loses about 5 % of the bus while the picture is
on. In this run the video was on for less than a third of the time, so the
total was 1 %.

### The line buffer: ping-pong

The beam needs the pixels at an exact time, but the bus delivers them whenever
it is free. A buffer between the two absorbs the difference. This is the FIFO
between a DMA engine and a DAC, as in any DSP system. Here it is two halves of
40 bytes:

```
screen line   38     39  |  40     41  |  42     43  |  44 ...
shown         -      -   |  row 0      |  row 1      |  row 2
fetched       row 0      |  row 1      |  row 2      |  row 3
```

While row r is shown from one half, on two screen lines since every pixel is
doubled, row r+1 is fetched into the other half. The fetch has 1600 clocks to
finish. If the bus was too busy and it didn't, `STATUS` bit 0 (underrun) is
set, and the testbench fails on that. The worst a single CPU access can hold
the bus is a flash read, about 85 clocks, so there is plenty of margin.

### Atomic read-modify-write: LOCK

`INC $nn` is three bus accesses: read the byte, write it back unchanged (a
6502 quirk), and write the result. If the video, or later a second CPU, got
the bus between the read and the write and changed the byte, the write would
destroy that change.

The CPU therefore has a new output, `lock`, high during the read and the first
write:

```verilog
assign lock = (state == S_ACC && is_rmw) || (state == S_RMW1);
```

While `lock` is high the wrapper skips the gap. CYC stays high from the read to
the last write, which is Wishbone's **RMW cycle**, so the arbiter can't switch
in between. In the run, 2 of the 785 read-modify-writes arrived just as the
video wanted the bus, and the video waited.

The video only reads, so this lesson doesn't need atomicity yet. It is
preparation for two CPUs. With a locked bus, `LSR lock` works as a
**test-and-clear**: the old bit 0 goes into carry and the byte's bit 0 becomes
0, in one indivisible step. That is enough to build a spinlock:

```
spin:   lsr lock        ; carry = was it free (1)? - and now it is taken (0)
        bcc spin        ; it was already taken: try again
        ...             ; critical section
        lda #1
        sta lock        ; release
```

## How the testbench checks it

- **The text** on the UART, as in 14.
- **VGA timing** from the sync wires alone: 800 clocks a line, 420,000 a frame,
  and hsync in the right place on every captured line.
- **The picture**: one frame captured from the pixel wire (640x480), and every
  pixel compared with the RAM: rows doubled, 40 black lines above and below.
  1432 picture pixels, 0 differences.
- **No underrun**: every row arrived in time.
- **Atomicity**: no DMA transfer between the read and the last write of an RMW.
- **Bus protocol**: a checker on the shared bus enforces Wishbone's basic rule:
  once STB is up, ADR, WE and the write data stay unchanged until ACK. It is
  the kind of **bus monitor** that real verification puts on every bus.

Planted bugs, each caught:

| Bug | Caught by |
|---|---|
| `no-lock`: the CPU releases the bus inside RMW | atomicity check |
| `cpu-hogs`: the CPU never drops CYC (as in 14) | underrun; the screen differs from RAM |
| `arb-preempt`: the arbiter ignores "keep" | protocol checker: request changed before ACK |
| `ack-ungated`: ACK goes to both masters | atomicity check (the video "receives" CPU data) |
| `half-swap`: the DMA fills the wrong buffer half | the screen differs from RAM |
| `hsync-late`: the sync pulse 4 pixels late | VGA timing check |

## The other way: how the Atari did it

On the Atari the CPU never releases the bus, so it never pays for the gap. When
ANTIC (the video chip) needs a byte, it pulls the 6502's **RDY** low and simply
takes the bus. The CPU loses only the cycles the video uses, but this is a
special arrangement between two particular chips, not a shared bus that any
master can join. Wishbone's way is slower for a 6502 but general: a third
master (a second CPU, a disk DMA) needs no change to the other two.

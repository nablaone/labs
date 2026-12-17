# 21-6502-gpu: a small GPU, line drawing in hardware

In lessons 15-19 the CPU drew every pixel itself: compute the byte, read it,
OR in the bit, write it back, about 50 instructions per pixel. Here a **GPU**
does it. The CPU only sends "a line from (x0,y0) to (x1,y1)", and **four
drawing cores** turn lines into pixels, one pixel per clock each, in the GPU's
own **video RAM**. The CPU's bus never carries a pixel.

The SoC is lesson 20's (a 6502 on AHB-Lite and APB). The GPU is one more APB
peripheral, at `$D400`, where the video was in lessons 15-19.

```
make            # 4 engines, 4 VRAM banks (~30 s)
make one        # the same picture with 1 engine
make oneport    # 4 engines sharing 1 memory port
make wave
make lint
```

```
HELLO FROM THE 6502 GPU SOC
GPU: 132 LINES, STREAMED
GPU: 132 LINES, QUEUED
BYE

GPU: 4 engine(s), 4 VRAM bank(s); 264 lines, 52796 pixels written
  engine 0: 143 lines, 29615 pixels,     0 stall clocks (bank taken)
  engine 1:  74 lines, 13689 pixels,  1964 stall clocks (bank taken)
  engine 2:  28 lines,  5565 pixels,  3663 stall clocks (bank taken)
  engine 3:  19 lines,  3927 pixels,  5371 stall clocks (bank taken)
run 1, streamed: 36640 clocks, the engines 18% busy (the CPU sends a line every 277 clocks)
run 2, queued:   CPU filled the FIFO in 29842 clocks; the GPU then drew in 9320 clocks = 2.83 pixels per clock
...
screen: 17654 pixels set (reference 17654), 0 screen pixels differ from the reference; saved to build/screen.pbm
PASS
```

```
         APB (registers)
  CPU ----------------> [ command FIFO ] --> dispatcher --> engine 0 --+
                         256 lines            (next line   engine 1 --+--> bank arbiters
                                               to a free   engine 2 --+       |
                                               engine)     engine 3 --+       v
                                                                       [ VRAM: 4 banks ]
                                                                              |
                                                    VGA <-- scan-out <--------+
```

| Dir / file | What it is |
|---|---|
| `gpu/gpu.v` | registers, the command FIFO, the dispatcher, bank arbiters, VRAM, scan-out |
| `gpu/line_engine.v` | one drawing core: Bresenham, one pixel per clock |
| `gpu/vram_bank.v` | one VRAM bank: 1 bit per word, a read port (display) and a write port (drawing) |
| `cache/ahb_cache.v` | lesson 20's flash cache, now 1 KB (see "Feeding the GPU") |
| `bus/ahb2apb.v` | the bridge, with a third peripheral select: the GPU |
| `firmware/firmware.s` | sends a 132-line picture twice: streamed, then queued |
| `tb.v` | VGA monitor, a reference drawing, GPU statistics |

The rest is lesson 20's.

## The GPU's job split

| | Lessons 15-19 | Here |
|---|---|---|
| Who computes pixels | the CPU, about 50 instructions each | the line engines, 1 clock each |
| Where the picture lives | system RAM, shared with the CPU | the GPU's own VRAM |
| Who reads it for the screen | the video DMA, over the shared bus | the scan-out, inside the GPU |
| What crosses the CPU's bus | every pixel and every display fetch | 6 bytes per line |

Every real GPU makes this split. The CPU says *what* to draw in a compact form
(commands), and the GPU owns the memory and does the bulk work next to it. The
command FIFO decouples the two: the CPU doesn't wait for a line to be drawn,
only for room in the FIFO.

## A drawing core: Bresenham

A line from (x0,y0) to (x1,y1) without division or multiplication
(`gpu/line_engine.v`):

```
dx = |x1 - x0|,  dy = -|y1 - y0|,  err = dx + dy
loop: plot (x, y); stop at (x1, y1)
      e2 = 2 err
      if e2 >= dy: err += dy, x += sx      (step in x)
      if e2 <= dx: err += dx, y += sy      (step in y)
```

`err` tracks how far the ideal line is from the pixel just drawn. Each step
moves x, y or both, whichever keeps the error smallest. In signal terms it is
a **digital differential analyser**, an accumulator that overflows at the rate
of the slope. It is the same structure as the phase accumulator of an NCO
(numerically controlled oscillator), where the overflows are the steps. As
hardware it is two adders and two comparators per clock: one pixel every
clock.

## Several cores: the dispatcher

Commands wait in a 256-line FIFO. Each clock, the **dispatcher** hands the
line at the head to the first idle engine. The lines are independent, so
**any engine can draw any line**. That is data parallelism, the same kind a
real GPU exploits with thousands of cores on thousands of pixels.

Two things make it this easy here:
- **No ordering problem:** the drawing only *sets* pixels, so two overlapping
  lines give the same result in any order. With colours or erasing, the last
  line to be drawn would have to win, and a parallel GPU has to keep that
  order on purpose. Real GPUs do, in the stage that writes pixels (exercise 40).
- **Fixed priority:** engine 0 gets a line whenever it's free, so it draws
  the most (143 of 264 lines). The load is uneven, but every engine is either
  drawing or idle with nothing left to take.

## The memory wall

An engine draws a pixel per clock *if the memory lets it*. A RAM port does one
write per clock. Put four engines on one port and they take turns:

| Build | GPU time, queued run | Pixels per clock |
|---|---|---|
| 1 engine (`make one`) | 26,530 clocks | 0.99 |
| 4 engines, 1 VRAM port (`make oneport`) | 26,400 clocks | 0.99 |
| 4 engines, 4 banks, skewed (**`make`**) | **9,320 clocks** | **2.83** |
| 4 engines, 4 banks, `bank = x mod 4` (no skew) | 10,040 clocks | 2.62 |
| 4 engines, no bank arbitration (a planted bug, wrong picture) | 6,710 clocks | 3.93 |

Four engines on one port are **no faster** than one: 30,000 stall clocks
each for engines 1-3. Adding compute without adding memory bandwidth buys
nothing. This is the central fact of GPU design, and the reason GPUs carry
the widest memory systems in the computer.

The fix is **banking**. The VRAM is cut into 4 banks, each with its own write
port, and a pixel's bank comes from its coordinates:

```
bank = (x + 2y) mod 4,    address in the bank = y * 80 + x / 4
```

- Four neighbours in a row are in four different banks. The scan-out reads one
  word from every bank at once, which gives 4 pixels, one from each.
- Two engines drawing in different banks don't disturb each other. If they
  want the same bank in the same clock, the lower-numbered one wins and the
  other **stalls** for a clock (the "stall clocks" in the output).
- The **skew** (`+ 2y`) moves a vertical or diagonal line from bank to bank
  too. With plain `x mod 4`, a vertical line stays in one bank for its whole
  length. This picture has few vertical lines, so the skew wins only 7 %, but
  with a screen full of them it would matter far more.

2.83 rather than 4 pixels per clock: the stalls cost the difference, and so
does the tail, when the last few long lines are left on fewer engines than
four. Without arbitration (the planted bug) it would do 3.93, but two engines
write the same bank in the same clock and one pixel is lost.

Banking is how real memory systems multiply bandwidth: DRAM chips have 8-16
banks, GPUs spread addresses over many memory channels, and on-chip "shared
memory" is banked exactly like this, bank conflicts and all.

## Feeding the GPU

Run 1 sends each line as soon as the CPU has computed it, with the GPU
drawing all the while. It takes about 36,700 clocks **with 1 engine or 4**. The
CPU needs 277 clocks to compute and send one line (six APB writes and the fan
arithmetic, on a 2-clocks-per-cycle 6502). One engine draws an average line
in 201 clocks, so even a single engine mostly waits: 71 % busy, and 18 % with
four. More cores can't help when the work doesn't arrive fast enough. This is
Amdahl's law, and in graphics it is called **draw-call overhead**: real
drivers batch thousands of primitives into one command buffer for exactly
this reason.

Run 2 shows the GPU alone. HOLD stops the dispatcher, the CPU queues all 132
lines (29,842 clocks), and HOLD is released. Now the 4 engines finish in
9,320 clocks.

The flash cache had to grow first. At lesson 20's 256 bytes, the line routine
and the picture loop evicted each other: 465 misses of about 200 clocks, and
559 clocks per line. At 1 KB the whole program fits, with 61 misses, all
compulsory (lesson 18 ran into the same thing).

## The scan-out

VRAM has a second port on every bank, used only for display. The scan-out
reads one word from every bank for the pixels it needs, which gives four
neighbouring pixels at once, and picks the right bit. Block RAM answers a
clock after the address, so hsync and vsync are delayed by a clock too, to
stay lined up with the pixels. Drawing and display never wait for each other:
two ports, two jobs.

The picture is shown while it is being drawn. A real GPU draws into a second
buffer and swaps them in the vertical blank (**double buffering**), so a
half-finished frame never appears. That is exercise 39.

## Registers ($D400)

| Offset | Write | Read |
|---|---|---|
| 0 | X0, low byte | lines in the FIFO |
| 1 | X0, bit 8 | |
| 2 | Y0 | |
| 3 | X1, low byte | |
| 4 | X1, bit 8 | |
| 5 | Y1: the line goes into the FIFO | |
| 6 | | STATUS: bit 0 FIFO full, bit 1 busy |
| 7 | CTRL: bit 0 HOLD | CTRL |

Coordinates are not clipped: 0-319 and 0-199 only.

## How the testbench checks it

- **A reference picture:** every line entering the FIFO is logged, and the
  testbench draws them all again with its own Bresenham. The captured VGA
  frame must match it pixel for pixel, which checks the engines, the
  arbiters, the banking and the scan-out together.
- **Every line complete:** the pixels written (grants) must equal the
  reference's pixel count. A lost or doubled line shows up even when the
  screen happens to look right.
- 2 × 132 lines, the same both times; nothing written into a full FIFO; VGA
  timing; the UART text.

| Planted bug | Caught by |
|---|---|
| `bank-double-grant`: two engines may write one bank in the same clock | screen differs from the reference |
| `wrong-y-step`: a line steps y the wrong way | timeout: the engine never reaches its end point |
| `scanout-no-delay`: the bank select isn't delayed with the data | screen differs |
| `pop-while-hold`: the FIFO is popped while HOLD is on | pixels written != pixels in the lines |
| `start-busy-engine`: a line is given to an engine that is still busy | pixels written != pixels in the lines |

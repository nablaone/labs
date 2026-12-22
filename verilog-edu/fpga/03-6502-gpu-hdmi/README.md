# fpga/03-6502-gpu-hdmi: two 6502s, a GPU and a monitor

Lesson 17's two 6502 cores and lesson 21's GPU in one system on the Tang Nano
20K, with the picture on a real monitor over HDMI. The GPU moved from APB to
**Wishbone** and learned two new commands: **points** and **characters**.

```
make -j2 sim s1   # both test runs in parallel (about 1.5 minutes)
make bit          # synthesis, place and route, bitstream (about 1 minute)
make load         # into the FPGA's SRAM (gone at power-off)
make flash        # into the board's flash (loads at every power-on)
make term         # minicom; quit with Ctrl-A, then X
```

Connect the board's HDMI to a monitor. It shows a title, two fans of lines, a
sine wave made of points, and whatever you type in `make term`:

```
HELLO WORLD FROM THE DUAL 6502 GPU SOC
CORE 0 DREW THE TEXT, CORE 1 THE LINES AND POINTS
PRESS A KEY:
GOT H
PRESS A KEY:
```

Enter starts a new row. **S1** starts the program again. The simulation saves
the expected picture as `build/screen.ppm`.

| LED | |
|---|---|
| LED0 | blinks: the PLL and the clock run |
| LED1 | lit during reset (power-on, or S1 held) |
| LED2 | lit once core 0 has written to the UART |
| LED3 | lit while core 1 runs |

## Files

| New here | |
|---|---|
| `top.v` | clocks, reset, LEDs, colours |
| `soc_gpu.v`, `bus/wb_intercon.v` | the system and its memory map |
| `gpu/wb_gpu.v` | the GPU: registers, FIFO, dispatcher, bank arbiters, scan-out |
| `gpu/char_engine.v`, `gpu/font_rom.v` | draws one 8x8 character |
| `gpu/vram_bank.v` | a bank of video RAM; it can now clear a pixel too |
| `hdmi/` | PLL, TMDS encoder, serializers |
| `font/font8x8.hex` | the font: [font8x8](https://github.com/dhepper/font8x8) by Daniel Hepper, public domain |
| `sim/` | simulation models of the four Gowin cells, lint settings |

Unchanged copies from earlier lessons: `cpu/`, `bus/wb_arbiter.v`, `ram/`,
`uart/` and `sysctl/` from `17-6502-dual`, `gpu/line_engine.v` from
`21-6502-gpu`, `rom/wb_rom.v` from `02-6502-soc`.

## Memory map

| Address | |
|---|---|
| `$0000-$01FF` | private to each core: zero page and stack |
| `$0200-$7FFF` | shared RAM |
| `$C000-$FFFF` | ROM with the firmware, except `$D000-$D7FF` |
| `$D200` | UART (interrupt to core 0) |
| `$D400` | GPU |
| `$D600` | system control: bit 1 lets core 1 run |

## GPU registers ($D400)

| Offset | Write | Read |
|---|---|---|
| 0, 1 | x0: low byte, bit 8 | 0: commands waiting |
| 2 | y0 | |
| 3, 4 | x1: low byte, bit 8 | |
| 5 | y1, and draw the **line** (x0,y0)-(x1,y1) | |
| 6 | | bit 0 FIFO full, bit 1 busy |
| 7 | bit 0 HOLD: queue, don't draw | same |
| 8 | y, and draw the **point** (x0,y) | |
| 9 | a code: draw the **character** at (x0,y0), then x0 += 8 | |
| 10 | bit 0 OPAQUE: characters clear their background | same |

Pixels outside 320x200 are dropped.

- **A point is a line** that ends where it starts, so it needed no new engine.
- **A character** has its own engine: a clock to read each row of the font,
  then a clock per pixel. x0 moves on by itself, so a string costs one write
  per character.
- **Clearing the screen** is 1000 opaque spaces.

**Order.** The engines work in parallel, so a later command can finish first.
It only matters when an opaque character overlaps something else. The firmware
waits for busy = 0 after clearing, before it draws.

## Two CPUs, one GPU

Core 0 writes the text while core 1 sends the lines and points. A line takes
six register writes, and the registers are shared: if core 0 wrote its x0
between core 1's writes, core 1's line would start in the wrong place. So each
command is sent inside lesson 17's spinlock.

## From pixels to HDMI

```
27 MHz --> PLL --> 126 MHz --> / 5 --> 25.2 MHz: CPUs, bus, GPU, pixels
                      |                    |
                      +---> serializers <--+-- TMDS encoders <-- hsync, vsync, de, colour
                                 |
                                 +--> 3 data pairs + clock pair
```

- **One clock.** 640x480 at 60 Hz needs a pixel every 25.2 MHz period, and the
  CPUs run at the same clock, so no signal crosses between clocks.
- **TMDS** turns 8 bits of colour into 10 bits with few transitions and no DC
  on average (`hdmi/tmds_encoder.v`).
- **Serializers.** 10 bits per pixel is 252 Mbit/s on each pair. The FPGA's
  I/O blocks shift them out on both edges of 126 MHz.
- It is the DVI part of HDMI: picture, no sound.
- S1 doesn't reset the scan-out, so the monitor doesn't lose the signal.

Colours: `INK` and `PAPER` in `top.v`.

## Resources (from `build/nextpnr.log`)

| | Used | Of |
|---|---|---|
| LUT4 | 4425 | 20 736 (21 %) |
| Flip-flops | 989 | 15 552 (6 %) |
| Block RAM | 34 | 46 (73 %) |
| Fastest clock | 49.8 MHz | 25.2 MHz needed |

## How it is tested

`tb.v` includes a monitor that sees only the HDMI wires. It recovers the
10-bit words, decodes them, checks the timing and captures a frame. The
testbench also draws every GPU command itself, and all 640x480 pixels must
match. `make s1` presses S1 and checks that the picture comes back clean with
the sync never interrupted.

On the board: the picture shows on a monitor over HDMI, and the UART was tested
with the greeting, single keys, and a burst of 13
characters without loss.

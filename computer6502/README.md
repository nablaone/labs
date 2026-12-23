# computer6502

A new computer around the 6502, on a Tang Nano 20K FPGA board. It runs FreeRTOS
with a command line on the UART. The same text appears on an HDMI monitor, with
an analog clock in the top right corner.

It is put together from two other projects in this repo: the dual-6502 system
from `verilog-edu/fpga/03-6502-gpu-hdmi` and the FreeRTOS port from
`freertos-atari`. Everything needed is copied here.

```
make          # build the firmware, then run all tests (first run fetches FreeRTOS)
make bit      # synthesis, place and route: build/top.fs (about 1.5 minutes)
make load     # into the FPGA (gone at power-off)
make flash    # into the board's flash (starts at every power-on)
make term     # serial terminal, 115200 baud; quit with Ctrl-A, then X
```

Tools: `brew install cc65 icarus-verilog verilator yosys nextpnr-himbaechel
openfpgaloader minicom` and `uv tool install apycula`.

**Status:** all tests pass in simulation, and it runs on the board with the
placement that the Makefile selects (`SEED`). See "Bad placements" below.

## Commands

| | |
|---|---|
| `help` | list the commands |
| `time`, `time HH:MM[:SS]` | show or set the time (starts at 00:00:00: there is no battery-backed clock) |
| `uptime` | seconds since reset |
| `tasks` | every task: state, priority, fewest stack bytes ever free |
| `top` | CPU time per task (wrong after 5 days: the counter wraps) |
| `heap` | FreeRTOS heap |
| `mem HEXADDR` | 64 bytes of memory |
| `led N` | switch LED2-LED5 |
| `echo TEXT`, `clear`, `reboot` | |

To add one: write a function and put it in the `commands` table in `fw/shell.c`.

The S1 button resets the computer. LED0 blinks while the clock runs, LED1 is lit
while core 1 runs.

## Two cores

| Core | Runs | Files |
|---|---|---|
| 0 | FreeRTOS: `clock` (priority 3) moves the time on every second; `shell` (2) sleeps until the UART interrupt wakes it | `fw/clock.c`, `fw/shell.c`, `fw/board.c` |
| 1 | the display, without FreeRTOS: the text terminal and the clock face | `fw/display.c` |

Core 0 passes text through a ring buffer in shared RAM, and the time through
four bytes (`fw/shared.h`). Each variable has one writer, so no lock is needed.
Only core 1 touches the GPU.

- **The clock is on top of the text.** Text in the first 10 rows, columns 30-39,
  is hidden until it scrolls or is cleared away. It is always on the UART.
- **Scrolling.** The GPU can't scroll, so core 1 keeps the text in RAM and
  redraws the characters that changed.

## Memory map

| Address | |
|---|---|
| `$0000-$01FF` | zero page and stack: each core has its own |
| `$0200-$5FFF` | shared RAM; about 11 KB free |
| `$6000` | UART, 16550 layout, 16-byte receive FIFO (interrupt) |
| `$6100` | GPU: lines, points, characters, 320x200 |
| `$6200` | timer: 100 Hz tick (interrupt), free-running 100 us counter |
| `$6300` | system control: start core 1, LEDs, reset |
| `$6800-$FFFF` | ROM, 38 KB; about 5 KB free |

The registers are described at the top of each file in `rtl/`.

New in the hardware, compared with the system it comes from: the timer, the
UART's FIFO, the GPU's ERASE bit (a line can clear pixels, which removes an old
clock hand), software reset, and the memory map with the ROM in one piece.

## The FreeRTOS port

`port/` is the Atari port with a new interrupt entry and tick timer. A context
switch copies the used part of the hardware stack and cc65's zero page to the
task's own stack; `../freertos-atari/README.md` explains it in detail. The
kernel is the unmodified V11.3.3.

## Resources

| | Used | Of |
|---|---|---|
| LUT4 | 4891 | 20 736 (23 %) |
| Flip-flops | 1161 | 15 552 (7 %) |
| Block RAM | 40 | 46 (86 %) |
| Fastest clock | 39.0 MHz | 25.2 MHz needed |

## Tests

`make unit` tests the timer, the UART FIFO and the GPU's ERASE bit. `make sim`
runs the real firmware on the whole computer (without the PLL and the HDMI
pins) in four parallel parts. It types commands, and compares the screen, pixel
by pixel, with a terminal and a clock drawn independently from the UART's
output. The clock test saves `build/screen.ppm`.

## Bad placements

On the board, 4 of 15 placements of this design crashed at boot, each in its
own way but the same way every time, although nextpnr reported no problem. What
is known:

- The same netlist works with other seeds, so the Verilog and firmware are fine.
- Not too high a clock: a bad layout prints the same garbage at 12.6 MHz.
- Not the packer's version: apycula 0.32 and 0.36 give the same failures.
- Not the block RAMs' contents: in two bad layouts a memory test found no error.
- Clock skew (a hold violation) would fit, but that is not proven.

`fpga/03-6502-gpu-hdmi` uses the same tools and most of the same Verilog, so it
may be affected too.

## Next

- An SD card. The bus arbiter has a free port for DMA. A FAT library will not
  fit in the 5 KB of ROM that are left, so programs should then load into RAM.
- FreeRTOS on both cores. Each core's zero page and stack are private, so a
  task's context must be moved by the core that ran it.

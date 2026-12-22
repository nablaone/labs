# fpga/02-6502-soc: the 6502 SoC on the Tang Nano 20K

The SoC from `14-6502-soc` runs on the board: the 6502, the Wishbone bus,
40 KB of RAM, the framebuffer and the 16550 UART, with the same firmware.
The CPU, bus, RAM, framebuffer and UART files are used straight from
`../../14-6502-soc`; this lesson adds the files below around them.

| File | |
|---|---|
| `wb_rom.v` | 16 KB ROM at `$C000-$FFFF`, filled from `firmware/rom.hex`: replaces 14's SPI flash controller |
| `soc_fpga.v` | 14's `soc.v` with the ROM in place of the flash controller; same memory map |
| `top.v` | power-on reset, button S1 as reset, status LEDs |
| `tb.v` | the board and the PC at the real 27 MHz: checks the text, the picture and the S1 reset |
| `firmware/firmware.s`, `soc.cfg` | copies of 14's firmware and linker map; only the UART divisor differs |
| `firmware/rom.hex` | the assembled ROM image (committed; rebuilt if cc65 is installed) |

## Run it

```
make            # assemble, simulate: PASS
make bit        # synthesis, place and route, bitstream (about 1.5 minutes)
make load       # into the FPGA's SRAM (gone at power-off)
make flash      # into the board's flash (loads at every power-on)
make term       # minicom; quit with Ctrl-A, then X
```

Loading the bitstream starts the 6502, so the greeting is usually sent
before `make term` opens. **Press S1** (the button next to the USB-C
connector, on the left with the connector at the top) to reset the CPU and
watch it run again:

```
HELLO FROM THE 6502 SOC
FRAMEBUFFER: BORDER AND X DRAWN
PRESS A KEY: a
GOT a
BYE
```

After BYE the CPU loops on one `JMP`; S1 starts it again.

| LED | |
|---|---|
| LED0 | blinks: the clock runs, the bitstream is loaded |
| LED1 | lit while reset is held (power-on, or S1 pressed) |
| LED2 | lit once the CPU has written to the UART: the firmware is running |

Tested on the board: the full text arrives, and a typed key reaches the
6502 through the UART's receive interrupt.

## What had to change from simulation

**The firmware's home.** In 14 the CPU reads its firmware from an SPI
flash chip, about 82 clocks a byte. The Tang Nano 20K has one flash chip,
and it holds the FPGA's own bitstream, starting at address 0, on the FPGA's
configuration pins. So the firmware goes into block RAM instead: `wb_rom.v`
is `wb_ram.v` without the write, plus `$readmemh`. yosys puts the file's
contents into the bitstream, so the ROM is already full when the FPGA
starts. Icarus reads the same file, so simulation and hardware run the same
bytes. A ROM read takes 2 clocks; the boot code still copies MAIN into RAM,
which is now unnecessary but harmless.

**The baud rate.** The 16550 divides its clock by 16 x the divisor. 14 runs
at 1.8432 MHz, the classic UART crystal, where divisor 1 gives 115200. At
27 MHz the closest is 15:

```
27 000 000 / (16 x 15) = 112 500 baud      2.3 % below 115200
27 000 000 / (16 x 14) = 120 536 baud      4.6 % above
```

This lesson's copy of `firmware.s` writes 15 to the divisor register
instead of 1; that is the only difference from 14's.
A terminal at 115200 still reads it: the receiver resyncs on every start
bit, so the error only has to stay under about half a bit by the tenth bit
(roughly 4-5 %, shared between both ends).

**Reset.** The simulation drives `rst` from the testbench. On the board,
`top.v` holds reset for 2^15 clocks after the bitstream loads (the same
power-on counter as `01-uart-echo`) and while S1 is pressed. S1 is an
asynchronous input, so it goes through two flip-flops first, like the
UART's receive line.

**Clock.** The 6502 runs at the oscillator's 27 MHz, 15 times the Atari's
1.79 MHz. nextpnr reports about 48 MHz as the routed design's limit, so
there is margin.

## Resources (from `build/nextpnr.log`)

| | Used | Of |
|---|---|---|
| LUT4 | 1533 | 20 736 (7 %) |
| Flip-flops | 288 | 15 552 (2 %) |
| Block RAM | 33 | 46: RAM 40 KB, framebuffer 8 KB, ROM 16 KB |

## Simulation vs 14

```
651756 clocks, 99289 instructions; 325878 clocks (50%) waiting for ACK
bus cycles: RAM 290030, framebuffer 20370, ROM 5163, UART 10315
```

The ROM ends the flash's 82-clock reads, but at 240 clocks per UART bit
(16 x 15) the CPU spends most of its time polling the UART for room to
send. It now executes about 99 000 instructions instead of 14's 69 000,
most of them that wait loop.

## Next

The framebuffer's video port is unused (`top.v` ties its address to 0).
The board has an HDMI connector wired to FPGA pins, so a video lesson can
show the border and the X on a monitor. See `../docs/tang-nano-20k.md`.

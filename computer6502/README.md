# computer6502

A new computer with two 6502 cores, on a Tang Nano 20K FPGA board. It runs
FreeRTOS on both cores, with a command line on the UART. The same text appears on an HDMI monitor, with
an analog clock in the top right corner.

It is put together from two other projects in this repo: the dual-6502 system
from `verilog-edu/fpga/03-6502-gpu-hdmi` and the FreeRTOS port from
`freertos-atari`. Everything needed is copied here.

```
make          # build the firmware, then run all tests (first run fetches FreeRTOS)
make bit      # the hardware: synthesis, place and route: build/top.fs (about 1.5 minutes)
make load     # the hardware into the FPGA (gone at power-off)
make flash    # the hardware into the board's flash (there at every power-on)
make run      # send the firmware over the UART and start it (a few seconds)
make mctest   # the multicore hardware test on the board for 40 seconds; then make run
make rtostest # the same for FreeRTOS on both cores
make ramtest  # the SDRAM: fill it, wait a minute, compare
make sdcard DISK=disk4   # put the firmware on an SD card in the Mac's reader (see Booting)
make term     # serial terminal, 115200 baud; quit with Ctrl-A, then X
```

The FPGA holds only the hardware and a boot ROM. The firmware goes into RAM, so
after a power-on it comes from the SD card, or you **send it with `make run`**.
Close the terminal first: two programs can't share the port.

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
| `tasks` | every task: state (`run0`, `run1`: running, on that core), priority, fewest stack bytes ever free |
| `top` | CPU time per task, 100 % = one core (wrong after 5 days: the counter wraps) |
| `heap` | FreeRTOS heap |
| `mem HEXADDR` | 64 bytes of memory |
| `led N` | switch LED2-LED5 |
| `save` | write the running program to the SD card, so that it starts at power-on |
| `echo TEXT`, `clear`, `reboot` | |

To add one: write a function and put it in the `commands` table in `fw/shell.c`.

The S1 button resets the computer. LED0 blinks while the clock runs, LED1 is lit
while core 1 runs.

## The tasks

One FreeRTOS schedules both cores. Any task runs on any core, and may move at
every switch.

| Task | Priority | |
|---|---|---|
| `clock` | 3 | moves the time on every second (`fw/clock.c`) |
| `shell` | 2 | the command line; sleeps until the UART interrupt wakes it (`fw/shell.c`) |
| `display` | 1 | draws the text and the clock face; the only one that touches the GPU (`fw/display.c`) |
| `IDLE0`, `IDLE1` | 0 | sleep with `WAI`, so that an idle core leaves the bus to the other |

The others pass text to the display through a ring buffer, and the time through
four bytes (`fw/shared.h`).

- **The clock is on top of the text.** Text in the first 10 rows, columns 30-39,
  is hidden until it scrolls or is cleared away. It is always on the UART.
- **Scrolling.** The GPU can't scroll, so the display keeps the text in RAM and
  redraws the characters that changed.

## Booting

After every reset the boot ROM (`boot/boot.s`) looks for a program:

1. **On the SD card:** it loads that, in about 0.6 s, with a dot for every 2 KB.
2. **Still in RAM**, if there is none on the card: RAM survives a reset (`reboot` or S1).
3. **Neither:** it waits for a loader on the UART.

Before it starts a program it listens for half a second, so `make run` always gets
in. With a program on the card, a reset goes back to that one: type `save` to keep
what you loaded with `make run`.

The boot messages stay on the screen, and the firmware goes on below them: the boot
ROM leaves its text at `$0100`.

A program is an image for address `$0200` with a small header: where it ends, a
CRC-16, the start address for each core and the interrupt handler. `make fw`
builds it as `build/computer.bin`. The image never changes while it runs (its
variables are elsewhere), so its CRC is still right after a reset.

`tools/load.py` asks the shell to reboot, then sends the image in blocks of 256
bytes. Each has a CRC and is repeated if it arrives damaged. If the program
hangs, press S1 when the tool says so. The format and the protocol are described
at the top of `boot/boot.s`.

### The SD card

The program is in a partition of its own, type `$7F`, in the card's ordinary
partition table (MBR). The image starts in the partition's first sector: no file
system. The boot ROM looks for the type, so the partition can be anywhere. A FAT
partition on the same card stays usable in other computers.

- **Prepare a card** in the Mac's reader: `make sdcard DISK=disk4` says what it
  would do, and with `WRITE=1` does it. It needs the admin password. If the card has no
  boot partition, `tools/sdcard.py` makes one in the unused sectors before the first
  partition. It saves the old sector 0 to a file first, and refuses disks that
  aren't removable cards, cards with a GPT, and gaps with something in them.
- **Update it** without taking the card out: `make run`, try the program, then type
  `save`. It writes the program from RAM and reads it back to compare.

`sd/sd.s` is the driver, for the boot ROM and the firmware: SPI mode, whole sectors,
old cards (up to 2 GB) and newer ones.

## Memory map

| Address | |
|---|---|
| `$0000-$01FF` | zero page and stack: each core has its own, in block RAM |
| `$0200-$EFFF` | shared RAM, in the SDRAM: the program, its variables, C stacks at the top; about 8 KB free |
| `$F000` | UART, 16550 layout, 64-byte receive FIFO (interrupt) |
| `$F100` | GPU: lines, points, characters, 320x200 in 256 colours |
| `$F200` | timer: 100 Hz tick (interrupt), free-running 100 us counter |
| `$F300` | system control: start core 1, LEDs, reset |
| `$F400` | interrupt controller: which core gets which interrupt, and doorbells between the cores |
| `$F500` | SPI, for the SD card |
| `$F800-$FFFF` | boot ROM, 2 KB; 0.7 KB free |

The registers are described at the top of each file in `rtl/`.

New in the hardware, compared with the system it comes from: the timer, the
UART's FIFO, the GPU's ERASE bit (a line can clear pixels, which removes an old
clock hand), software reset, the boot ROM and the memory map.

## The SDRAM

The 60 KB of shared RAM are in the 8 MB SDRAM inside the FPGA's package. The rest of it
isn't reachable for the CPUs yet: a 6502 has 16 address bits. Zero page and stacks are
still in block RAM.

- **`rtl/sdram.v`** is the controller: start-up, reading, writing, and refresh, which
  the chip needs 4096 times in 64 ms. Refresh goes on while the CPUs are in reset, so a
  program in RAM survives.
- **`rtl/wb_cache.v`** is a cache of 8 KB in front of it. It is behind the arbiter, so both
  cores use the same one: there are no two copies that could differ.
- **`rtl/sdram_ports.v`** decides who is next: the monitor's lines first, then the CPUs and
  the GPU in turns.

| Address in the SDRAM | |
|---|---|
| `$000000-$00FFFF` | what the CPUs see at `$0200-$EFFF` |
| `$200000-$218FFF` | the picture: 200 rows of 512 bytes, of which 320 are shown |

**The picture** has one byte per pixel: 3 bits red, 3 green, 2 blue. A pixel's address is
`$200000 + 512 y + x`, so the hardware only puts bits next to each other, and drawing a pixel is
one write. Each row is on the screen for two lines; in that time the next one is
fetched into a line buffer, which takes about 6 % of the SDRAM's time. The GPU draws in the
order in which the commands were sent. After power-on the picture is random until the
boot ROM clears it, a few hundredths of a second later.

In simulation (the last column has the picture in the SDRAM too):

| | All in block RAM | SDRAM alone | With the cache | And the picture |
|---|---|---|---|---|
| 12 commands pasted at once | 0.36 s | characters lost | 0.36 s | 0.36 s |
| message to another task and back | 7.1 ms | (test fails) | 8.0 ms | 8.5 ms |
| one core's speed while the other one is busy | 75 % | 59 % | 74 % | 75 % |
| block RAMs in the whole design | 41 | 11 | 17 | 15 |

The simulated SDRAM (`sim/computer.cpp`) refuses commands that come too early, and spoils
rows that weren't refreshed in time. On the board, `make ramtest` waits a minute between
writing and reading. With refresh switched off as a test, the program itself was
gone after that minute.

The chip's connections have no pins on the outside; their places are from
[Project Apicula](https://github.com/YosysHQ/apicula/blob/master/doc/sdram.md).

## For two cores

What an operating system on both cores needs from the hardware:

| | |
|---|---|
| Who am I? | `CID` (opcode `$02`): A = core number |
| Atomic step | memory `LSR`, `INC`, ...: the other core can't get in between |
| Take a lock | `TAKE` (opcode `$03` abs, `$13` abs,X): take it, or sleep off the bus until it is released |
| Locks | `port/smp.s`: two recursive locks built on `TAKE`, as FreeRTOS wants them |
| Interrupt the other core | doorbells (`rtl/wb_intc.v`), about 17 us from core to core in C |
| Sleep | `WAI` (opcode `$CB`, as on the 65C02): stops until an interrupt, off the bus |

**Why WAI matters.** The cores share one bus, and a core in a waiting loop
fetches instructions all the time. That slows the other core to 74 % of its
speed; with `WAI`, it keeps 100 %. With interrupts masked, `WAI` only wakes up.
So the idle loop `sei`, look for work, `wai`, `cli` can't miss an interrupt.

**TAKE** is our own instruction. A lock is a byte in shared RAM: 1 = free, 0 =
taken. `TAKE` reads it and writes 0 in one go, as `LSR` does, with carry = 1 if
it was free. If it was taken, the core sleeps and watches the bus. When another
core writes to that address, it tries again by itself. That is the idea behind
`WFE` on ARM and `MONITOR`/`MWAIT` on x86. An interrupt ends the wait with
carry = 0, so handlers run while a core waits:

```
try:   TAKE lock
       bcc  try         ; an interrupt came first
       ...
       lda  #1
       sta  lock        ; release: wakes the other core
```

With both cores fighting for one lock, a turn (take, add 1 to a 24-bit counter,
give) takes 11 us, against 15 us with an `LSR` loop. Locks must be in shared RAM:
nobody else can write to `$0000-$01FF`, so nothing would wake the core.

`test/mc.c` tests all this without FreeRTOS: memory, atomic instructions, locks,
doorbells, interrupt routing, sleeping, stopping core 1, and everything at once.
To check the test itself, bugs were planted in the hardware: no bus lock, `WAI`
on the bus, `WAI` that needs I = 0, one answer for both doorbells, a shared zero
page; and for `TAKE`: not atomic, no wake-up, on the bus while waiting, deaf to
interrupts, woken by masked ones. It fails with each of them. A `TAKE` that isn't
atomic passed at first: it needed a test where both cores reach for a free lock in
the same few clocks.

## The FreeRTOS port

`port/` started as the one-core Atari port. A context switch copies the used part
of the hardware stack and cc65's zero page to the task's own stack;
`../freertos-atari/README.md` explains it in detail. That stack is in shared RAM,
so the other core can go on with the task. The kernel is the unmodified V11.3.3 in
its SMP configuration (`configNUMBER_OF_CORES` 2).

What two cores need on top:

- **Critical sections** mask interrupts *and* take the kernel's two locks
  (`port/smp.s`).
- **"Switch tasks!"** to the other core is a doorbell.
- **Private to each core:** the C stack for interrupts, and in zero page the
  nesting count of critical sections.
- **Function pointers.** cc65 calls them through `jmpvec`, a JMP that it modifies,
  in ordinary RAM. Two cores would jump to each other's targets. Here it is in
  zero page and saved with the task (`fw/crt0.s`).
- **The 100 us counter** is read in four parts, so it has a lock of its own
  (`fw/time.s`). The kernel reads it in the middle of a task switch, where a
  critical section isn't allowed.
- **A crash** (failed assert, stack overflow) stops both cores, then prints.

The timer and the UART interrupt core 0. A tick with a task switch masks
interrupts there for about 2 ms, in which 23 characters can arrive. The UART's FIFO holds
64, and the interrupt code empties it between its steps too (`rx_poll` in
`fw/board.c`). (With a FIFO of 16, about 1 in 140 pasted commands lost a character on the
board after the picture moved to the SDRAM.)

**What it costs.** Two cores do about 1.4 times the work of one: they share one
bus. The kernel is compiled C on an 8-bit CPU: a task switch takes about 1 ms, and
a notification to another task and back 8.5 ms. Only one core at a time can be in the
kernel, so programs that talk a lot gain nothing: the console is slower than it was
with FreeRTOS on core 0 only (12 commands pasted at once: 0.35 s, before 0.18 s).

Core affinity (tying a task to a core) is off: cc65 can't compile that part.

`test/rtos.c` tests the port: both cores at once, a task's state through switches
and moves, critical sections, suspending the scheduler, a mutex, a queue,
notifications, exact delays under load, creating and deleting tasks. It fails with
each of these bugs planted in the port: no locks, no doorbell, one interrupt stack
for both cores, `jmpvec` shared or not saved.

## Resources

| | Used | Of |
|---|---|---|
| LUT4 | 4664 | 20 736 (22 %) |
| Flip-flops | 1271 | 15 552 (8 %) |
| Block RAM | 15 | 46 (33 %) |
| Fastest clock | 36.3 MHz | 25.2 MHz needed |

## Tests

`make unit` tests the timer, the UART FIFO, the GPU (drawing, colours, and a
whole frame for the monitor), the SPI, and the cache with random accesses over all 8 MB. `make sim`
runs the real firmware and the two test programs on the whole computer (without the
PLL and the HDMI pins) in eight parallel parts. It types commands, and compares the screen, pixel
by pixel, with a terminal and a clock drawn independently from the UART's
output. The clock test saves `build/screen.ppm`.
The card test boots from a simulated SD card: old and new kinds, slow, damaged, empty,
missing.

## Bad placements

On the board, 4 of 15 placements of an earlier version (firmware in ROM) crashed at boot, each in its
own way but the same way every time, although nextpnr reported no problem. With the
boot ROM, 4 of 4 were good. With the interrupt controller, 2 of 4 are bad (seeds
11 and 14: one is silent, one drops every second character). With
`TAKE`, 4 of 4 are good again. With the SD card's SPI, 3 of 4: seed 12 loses
characters, so seed 13 is used. With the SDRAM, 3 of 4: seed 14 drops every second
character. With the picture in the SDRAM, 2 of 4: 11 and 13 fail, 14 and 15 are good, so
seed 15 is used.
The firmware is no longer part of the bitstream, so changing it can't change the
placement. What is known:

- The same netlist works with other seeds, so the Verilog and firmware are fine.
- Not too high a clock: a bad layout prints the same garbage at 12.6 MHz.
- Not the packer's version: apycula 0.32 and 0.36 give the same failures.
- Not the block RAMs' contents: in two bad layouts a memory test found no error.
- Clock skew (a hold violation) would fit, but that is not proven.

`fpga/03-6502-gpu-hdmi` uses the same tools and most of the same Verilog, so it
may be affected too.

## Next

- The rest of the 8 MB SDRAM, through a window in the address space.
- A copy engine: from the SD card to the SDRAM, inside the SDRAM, and rectangles, like the
  Amiga's blitter. It would be one more port in `rtl/sdram_ports.v`.

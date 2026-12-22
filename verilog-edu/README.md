# verilog-edu

Small Verilog examples, from gates to CPU parts, as a first step towards building
a CPU: first the 6502 (8-bit, simpler), then RISC-V. Each example is a separate
directory with:

- the **design** (synthesizable hardware),
- a self-checking **testbench** `tb.v` (simulation only) that prints `PASS` or `FAIL`,
- a `Makefile` that includes the shared rules in `common.mk`.

## Requirements

```
brew install icarus-verilog          # required: iverilog + vvp
brew install verilator               # optional: make lint
brew install surfer                  # optional: make wave (GTKWave also works, but is no longer in Homebrew)
brew install cc65                    # optional: 14's firmware assembler (the built flash.hex is committed)
```

## Usage

```
make                  # compile and simulate every example, print a summary
make exercises        # the exercises (22 on): which ones pass
make 03-dff           # just one example
make lint             # Verilator lint of every design, ok/FAILED per example

cd 05-shift-register
make                  # compile + simulate, fails unless the testbench prints PASS
make wave             # open the waveform in Surfer (or GTKWave)
make lint             # Verilator lint of the design (not the testbench)
make lint-wrong       # 05 only: Verilator catching the deliberate = bug
make clean
```

Build output goes to `build/` in each example: `sim` (compiled simulation),
`sim.log`, and `wave.vcd` (waveforms).

## Exercises

Lessons 01-21 are finished designs to read. From 22 on, the directories are
**exercises** to write: a skeleton with a TODO region, a test suite, and a
goal. See [EXERCISES.md](EXERCISES.md) for how they work and the plan
(22-48: gates, then clocked logic, then buses and putting parts together).

## Examples

| Dir | Shows |
|---|---|
| `01-gates` | `assign`: combinational logic as permanent connections |
| `02-alu` | `always @(*)` + `case`: combinational block; `default` avoids latches; random testing |
| `03-dff` | `always @(posedge clk)`: D flip-flop with synchronous reset and enable |
| `04-counter` | register + adder feedback (like RISC-V `mtime`) |
| `05-shift-register` | **`<=` vs `=`**: why non-blocking assignment is required in clocked logic; `shift_bl.v` is wrong on purpose and `make lint-wrong` shows Verilator flagging it |
| `06-fsm` | state machine: the shape of a multi-cycle CPU's control unit |
| `07-ram` | block-RAM pattern, `$readmemh` initial contents (real RV32I instructions) |
| `08-regfile` | RISC-V register file: 32 x 32 bits, 2 combinational read ports, 1 clocked write port, `x0` = 0; old value before the write edge, new after |
| `09-6502-alu` | 6502 ALU with N V Z C flags: one adder for ADC, SBC and CMP (`a - b = a + ~b + 1`), signed overflow, rotate through carry; tested exhaustively (1.3 M cases) |
| `10-6502-regs` | 6502 registers A X Y SP P: load enables from one `din`, flags written through a mask (ADC: NVZC, INX: NZ only), stack at `$0100+SP`; the testbench plays the control unit and runs start-up code, ADC, CMP, PHA/PLA through the `09` ALU |
| `11-6502-pc` | 16-bit program counter: step, jump (load), branch with a **sign-extended** 8-bit offset; reset vector at `$FFFC`; the testbench fetches real 6502 machine code from `program.hex` and runs a loop in the same 29 clocks as a real 6502 |
| `12-6502-cpu` | **a tiny 6502**: the control unit as a state machine (FETCH, T1-T3) that decodes 22 opcodes and drives the 09-11 parts through select signals and muxes; the testbench is just memory and a clock, and the CPU runs `program.hex` in the same 86 clocks as a real 6502 |
| `13-6502-full` | **a complete NMOS 6502**: all 151 documented opcodes and 13 addressing modes, decimal mode, IRQ/NMI/BRK, cycle-exact; decode table (opcode -> addressing mode + operation) and one clock sequence per addressing mode. `make` runs a traced demo (interrupts from a device, BRK vs IRQ, the `JMP ($xxFF)` bug); `make dormann` runs Klaus Dormann's functional test (30.6 M instructions, every clock count checked; needs Verilator and a download) |
| `14-6502-soc` | **a 6502 system-on-chip on a Wishbone B4 bus**, one directory per part: `cpu/` (the 13 CPU plus a 6502-style RDY input and a Wishbone master), `bus/` (address decoder + data/ACK mux), `ram/`, `framebuffer/` (320x200x1, two ports), `flash/` (SPI flash controller: each byte is a 40-bit READ transaction), `uart/` (16550 registers). Atari 800XL memory map: RAM `$0000`, screen `$A000`, I/O `$D000` (UART at POKEY's `$D200`), flash in the OS ROM area with the vectors. `firmware/` is 6502 assembly (cc65): it boots from flash, copies itself to RAM, prints over the UART, draws on the screen and waits for a key by interrupt; the testbench is the board (flash chip, serial terminal) and saves the screen as `build/screen.pbm` |
| `15-6502-dma` | **two bus masters**: the CPU and a video DMA share the Wishbone bus through an **arbiter**. The CPU drops `CYC` after every access so the arbiter can switch, and holds it through read-modify-write instructions (a new `lock` output) so they are atomic. The video fetches each 40-byte picture row from RAM as one block cycle into a ping-pong line buffer and drives VGA 640x480; the testbench is also the monitor (timing, every pixel compared with RAM) and a Wishbone protocol checker |
| `16-6502-cache` | **execute in place**: the firmware runs straight from SPI flash through a **cache** (direct-mapped, 32 lines of 8 bytes: tag, line, byte). A miss reads the whole line as one **burst** (Wishbone `CTI`), so the flash controller keeps CS# low and streams 8 bytes for one command. The firmware times one routine with the cache off, cold and warm (22x faster warm); the testbench checks every byte the cache returns against the flash chip |
| `17-6502-dual` | **two 6502 cores**: a new instruction `CID` (opcode `$02`, A = core ID) and a core-ID register, core 1 held in reset until core 0 releases it, **private memory** for each core's zero page and stack (the 6502 can't move them), a round-robin arbiter. The firmware shows a **race** (two cores, LDA/ADC/STA: 189 of 400 increments lost), then the fixes: `INC` is atomic thanks to the bus lock, and an `LSR` **spinlock**. Both cores then draw the picture together |
| `18-6502-l1` | **an L1 cache in each core** (256 B, for the read-only flash region: code and constants, never I/O). The shared flash cache becomes the **L2** and grows to 1 KB: with the L1's shape it had the same 256-byte conflicts and helped with none of them. Bus load 90 % -> 27 %, the work phases 1.5x faster (`make nol1` runs the same firmware without L1s); the race now loses 1 update in 400 instead of 189: rarer, not fixed |
| `19-6502-coherence` | **cache coherence**: the L1s cache shared RAM too, kept consistent by **write-through** + **snoop-invalidate** (each cache watches the bus and drops lines other masters write); locked RMW reads bypass the cache. Core 1's polling moves off the bus into its cache. Measured: **false sharing** (variables in one line), **ping-pong** (counters written by both cores), **pollution** (the screen, now uncacheable). A testbench checker fails any stale read; the README goes on to write-back and MESI |
| `20-6502-ahb` | **ARM's AMBA buses**: lesson 16's SoC (one 6502, RAM, flash cache, UART) on **AHB-Lite** for memory and **APB** for peripherals, the layout of a Cortex-M microcontroller. AHB's address and data phases overlap (a two-stage pipeline the 6502 can't fill: 2 clocks per access, no gap clock), HREADY wait states, a data-phase multiplexer one clock behind the decoder, a RAM write bypass, **INCR8 bursts** from the cache to the flash (the next SEQ address announces the next byte), an AHB-to-APB **bridge** (SETUP, ACCESS: 4 clocks). Protocol checkers on all three buses |
| `21-6502-gpu` | **a small GPU** on the APB: the CPU sends lines (6 bytes each) into a 256-entry command FIFO, a dispatcher hands them to **4 Bresenham line engines** (one pixel per clock each, a DDA like an NCO's phase accumulator), drawing into the GPU's own **VRAM**, which a scan-out shows on VGA. The **memory wall**: 4 engines on one RAM port draw no faster than 1 (`make oneport`); **4 skewed banks** make them 2.85x faster. Streaming the lines, the CPU can't keep even one engine busy (draw-call overhead). The testbench redraws every line itself and compares the screen pixel for pixel |

## Conventions used

- `` `default_nettype none `` in every file: undeclared signals are errors, not silent new wires.
- `<=` in clocked blocks, `=` in combinational blocks; never mixed in one block.
- Every path assigns the output in combinational blocks (no unintended latches).
- Testbenches change inputs on the **falling** clock edge and check results just
  after the **rising** edge, so they never race the flip-flops.
- `$display`, `#delays`, `$finish` are simulation-only; they never appear in designs.
- Each example stands alone: parts from earlier lessons (the 6502 ALU, registers, PC) are copied in, not referenced with `../`. Change the original and the copies separately.
- One module per file, named after the file; every design passes `verilator --lint-only -Wall`.
- No comment starts with the word `verilator`: Verilator reads those as directives.

## Exercises

1. `02-alu`: add `op` codes for shift left/right and set-less-than (RISC-V `sll`, `srl`, `slt`). Extend the testbench.
2. `04-counter`: add a `cmp` input and an `irq` output that goes high when `count >= cmp` (RISC-V `mtimecmp`).
3. `06-fsm`: add a `DECODE` state between `FETCH` and `EXEC`.
4. `07-ram`: make it byte-writable with a 4-bit `wstrb` (needed for RISC-V `sb`/`sh`).
5. New example: a UART transmitter (start bit, 8 data bits, stop bit) with a testbench that decodes the serial line.
6. `08-regfile`: add a bypass, so a read of the register being written returns `wdata` in the same cycle (what a pipelined CPU needs).
7. `09-6502-alu`: add decimal mode (D flag): ADC and SBC on BCD digits, e.g. `0x19 + 0x28 = 0x47`.
8. `09-6502-alu`: add `BIT` (Z from `a & b`; N and V copied from bits 7 and 6 of `b`).
9. `10-6502-regs`: add `DEY`, `TSX` and `PHP`/`PLP` in the testbench (PHP pushes P with B=1; PLP ignores bits 5 and 4).
10. `11-6502-pc`: add `BEQ` (`F0`) and `DEX` (`CA`) to the testbench, and write a loop in `program.hex` that counts down from 5.
11. `11-6502-pc`: on a real 6502 a taken branch to another page (high byte of PC changes) takes 1 clock more. Count it.
12. `12-6502-cpu`: add `STX`/`STY` absolute (`8E`, `8C`): only `data_out` needs a select.
13. `12-6502-cpu`: add zero-page addressing (`LDA $nn` = `A5`, `STA $nn` = `85`, 3 clocks): the address is `{8'h00, adl}`.
14. `12-6502-cpu`: add `JSR`/`RTS` (`20`, `60`): push the return address on the stack with `sp_dec`, pull it with `sp_inc`.
15. `13-6502-full`: add the 65C02's `BRA`, `PHX`/`PLX`, `STZ` (new rows in the decode table; the sequencer already has the modes).
16. `13-6502-full`: run Dormann's `6502_interrupt_test` (it needs a feedback register that drives IRQ and NMI).
17. `14-6502-soc`: the firmware runs from RAM because each flash byte costs ~82 clocks. Run it straight from flash instead (link MAIN with `run = FL_E000`) and compare the clock counts; then add a one-line cache (the last 8 bytes read) to the flash controller.
18. `14-6502-soc`: add a timer at `$D300` (where the Atari's PIA sits) that raises IRQ every N clocks, and make the firmware blink a pixel.
19. `14-6502-soc`: the 6502 always uses the bus; most slaves answer in 1 clock, so every CPU cycle costs 2. Make the RAM answer in the same clock (combinational ACK, registered on the falling edge) and watch the wait percentage drop.
20. `14-6502-soc`: add VGA scan-out: 640x480 timing (hsync, vsync), each framebuffer pixel doubled, read through the video port.
21. `15-6502-dma`: give the video a vertical-blank interrupt (an IER-style enable bit in `CTRL`), and make the firmware wait for it instead of polling `FRAME`.
22. `15-6502-dma`: make the arbiter round-robin instead of fixed priority, and find out what happens to the video when the CPU reads from flash a lot.
23. `15-6502-dma`: the Atari way: keep the CPU's `CYC` high and let the arbiter steal cycles with RDY. Compare the clock counts with the gap version.
24. `15-6502-dma`: add a second 6502 as a third master, with its own reset vector, and protect a shared counter with the `LSR` spinlock from the README.
25. `16-6502-cache`: make the cache 2-way set-associative (two lines per index, replace the least recently used) and write a firmware loop whose code conflicts in the direct-mapped version.
26. `16-6502-cache`: **critical word first**: start the burst at the byte the CPU asked for (wrapping inside the line, Wishbone `BTE`) and answer as soon as it arrives.
27. `16-6502-cache`: add a cycle counter register, and let the firmware print the three benchmark times itself.
28. `17-6502-dual`: core 1 polls `go` through the bus (26 % of the bus while idle). Add a mailbox register in `sysctl` that raises core 1's IRQ, and let core 1 wait with an interrupt instead.
29. `17-6502-dual`: break the `bad-take` lock on purpose: find a change to the phase-3 loop (or add a third core) that makes the test-then-set version lose updates.
30. `17-6502-dual`: give each core its own cache (in front of the bus, for RAM too) and find out why the video then shows the wrong picture: cache coherence.
31. `18-6502-l1`: make the L1 2-way set-associative (two lines per index, evict the least recently used) and watch core 0's 2,175 conflict misses disappear.
32. `18-6502-l1`: shrink the L2 back to 256 bytes (`LINE_BITS = 5`) and to 512 bytes, and plot the draw phase time against the L2 size.
33. `19-6502-coherence`: make the counters uncacheable too (a second uncached region) and see whether the race and spinlock phases get faster than with the flash-only L1.
34. `19-6502-coherence`: write-back instead of write-through: a dirty bit per line, write the line back when it is evicted, and supply it on a snooped read (MESI with M and I only). Watch the video show the wrong picture until you do.
35. `20-6502-ahb`: bring the video DMA back as a second master: a **multi-layer** AHB, one AHB-Lite layer per master and an interconnect matrix that arbitrates per slave, so the CPU can read flash while the video reads RAM.
36. `20-6502-ahb`: a pipelined master: a DMA copy engine that moves a block RAM to RAM with back-to-back transfers (one per clock), and a test that needs the RAM's write bypass (remove it and watch the copy go wrong).
37. `20-6502-ahb`: errors: let the bridge report PSLVERR for an unmapped peripheral, turn it into AHB's two-clock HRESP = ERROR, and make the CPU take an NMI on it (a Cortex-M would take a BusFault).
38. `21-6502-gpu`: make the bank arbiters and the dispatcher round-robin. Does the queued run get faster, or only fairer?
39. `21-6502-gpu`: double buffering: two pictures in VRAM, the engines draw into one while the scan-out shows the other, and a FLIP register swaps them in the vertical blank.
40. `21-6502-gpu`: add a colour bit (set or clear) and keep the result in order: an erasing line must not finish before an earlier drawing line over the same pixels. Find the cheapest rule that guarantees it.
41. `21-6502-gpu`: a filled-rectangle command: one command, thousands of pixels. Let an engine write 4 pixels per clock along a row (one per bank), and measure how the CPU's cost per pixel falls.

## On a real FPGA

`fpga/` holds designs for the **Tang Nano 20K** (Gowin GW2AR-18), built
with open-source tools (yosys, nextpnr, apycula, openFPGALoader). Each one
has a testbench, like the lessons above, plus `make bit` / `make load` /
`make term`. Start with [`fpga/01-uart-echo`](fpga/01-uart-echo/README.md).

- [`fpga/01-uart-echo`](fpga/01-uart-echo/README.md): first design on the board, a UART that echoes with the case swapped.
- [`fpga/02-6502-soc`](fpga/02-6502-soc/README.md): the `14-6502-soc` system on the board, firmware in a block-RAM ROM, S1 as reset.
- [`fpga/03-6502-gpu-hdmi`](fpga/03-6502-gpu-hdmi/README.md): two 6502 cores (17) and the GPU (21) on one Wishbone bus; the GPU also draws points and characters, and the picture goes to a monitor over HDMI.
- [`fpga/docs/tang-nano-20k.md`](fpga/docs/tang-nano-20k.md): the board's pins and parts, from the schematic (`fpga/docs/fetch.sh` downloads the vendor PDFs).

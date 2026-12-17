# 20-6502-ahb: ARM's buses, AHB-Lite and APB

Lessons 14-19 used Wishbone, an open bus. Most chips you can buy use ARM's
**AMBA** buses instead: every Cortex-M microcontroller (STM32, nRF, RP2040)
has the same two-level layout as this lesson:

- **AHB-Lite** (Advanced High-performance Bus): the fast system bus for memory.
  It is **pipelined** and has **bursts**.
- **APB** (Advanced Peripheral Bus): a slow, simple bus for peripheral
  registers, behind a **bridge**.

The SoC is lesson 16's: one 6502, RAM, a flash cache and a UART. The
firmware is the same too, minus the video. With one master there's no
arbiter, and the video comes back in the GPU lesson. Only the buses change,
and the CPU can't tell.

```
make            # assemble (if cc65 is installed), build, run, check (~15 s)
make wave       # the buses: HTRANS, HADDR, HREADY; PSEL, PENABLE
make lint
```

```
HELLO FROM THE 6502 ON AHB
CACHE HITS $4EC6 MISSES $0018
PRESS A KEY:
GOT A
BYE

723249 clocks, 26278 instructions (27.5 clocks each)
CPU transfers, clocks each (address phase + data phase):
  RAM              6667 transfers, 2.0 clocks
  flash, hit      60511 transfers, 2.0 clocks
  flash, wait      6601 transfers, 85 clocks (a miss, or the cache off)
  APB              5762 transfers, 4.0 clocks
flash bus: 6561 single reads, 83 clocks each; 40 INCR8 bursts, 202 clocks each = 25 per byte
row table: cache off 483742 clocks, cold 15920, warm 14910 (32.4x faster than off)
PASS
```

```
                     AHB-Lite (system bus)
+------+  HADDR, HTRANS,      +---------+      +-------+
| 6502 |  HWRITE, HWDATA ---->| decoder |--+-->|  RAM  |  $0000-$BFFF
|      |<------ HRDATA, ------|  + mux  |  |   +-------+
+------+        HREADY        +---------+  |   +-------+   private    +-------+
                                           +-->| CACHE |--AHB-Lite--->| FLASH |--> SPI
                                           |   +-------+  (bursts)    +-------+
                                           |       ^ registers ($D500)
                                           |   +---------+    APB     |
                                           +-->| AHB-APB |------------+
                                               | bridge  |------------------> UART ($D200)
                                               +---------+
                                                $D000-$D7FF
```

| Dir / file | What it is |
|---|---|
| `cpu/cpu6502_ahb.v` | the 6502 as an AHB-Lite master |
| `bus/ahb_decoder.v` | address decoder (HSEL) and the data-phase multiplexer |
| `ram/ahb_ram.v` | RAM, zero wait states, with a write bypass |
| `cache/ahb_cache.v` | the flash cache: AHB slave, AHB master (INCR8 bursts), APB registers |
| `flash/ahb_spiflash.v` | SPI flash controller, an AHB slave that streams bursts |
| `bus/ahb2apb.v` | the AHB-to-APB bridge, with the APB select decoder |
| `uart/apb_uart16550.v` | the 16550 UART as an APB slave |
| `tb.v` | protocol checkers for all three buses, transfer timing per slave |

## AHB-Lite: two phases, overlapped

Wishbone does a transfer as one handshake: STB up, wait for ACK. AHB splits
every transfer into two phases, each at least one clock:

- **address phase:** the master drives `HADDR`, `HTRANS`, `HWRITE`, which say
  what and where;
- **data phase:** the next clock or later. `HWDATA` (master to slave) or
  `HRDATA` (slave to master) moves. A slow slave stretches this phase with
  `HREADY` low (wait states).

The key idea is that the phases **overlap**. The address of the next transfer
goes out in the same clock as the data of this one:

```
clock      1        2        3        4
HADDR    < A1     >< A2     >< A3     >
HRDATA            < D1     >< D2     >< D3     >
```

That is a two-stage pipeline, like a pipelined multiplier with its register
in the middle: a new operand goes in every clock, and the result comes out one
clock later. A pipelined master gets **one transfer per clock** from a
zero-wait slave, where Wishbone classic needs two (ask, ACK).

`HTRANS` says what kind of address phase this is:

| HTRANS | Name | Meaning |
|---|---|---|
| 00 | IDLE | no transfer: the slave must answer at once, with no wait states |
| 01 | BUSY | inside a burst, the master needs a pause (not used here) |
| 10 | NONSEQ | a single transfer, or the first of a burst: any address |
| 11 | SEQ | the next beat of a burst: the previous address + size |

`HREADY` is the bus's flow control, and it goes **everywhere**. The
data-phase slave drives it (`HREADYOUT`, through the multiplexer), and the
master and *every* slave see it. While it's low, the master holds its next
address phase, and no slave may accept a new one. A stalled data phase stalls
the whole pipeline, like a clock enable on every stage.

### Why the 6502 gets two clocks, not one

The 6502 can't use the pipeline. Its next address depends on the data it is
reading: the opcode decides what comes next, and a pointer decides where. The
address appears only after the clock edge that brings the data. So the master
alternates between an address phase (NONSEQ) and a data phase in which it has
nothing to ask (IDLE):

```
clock      1        2        3        4
HTRANS   < NONSEQ >< IDLE   >< NONSEQ >< IDLE   >
data              < D1     >          < D2     >
```

That makes two clocks per 6502 cycle, against three in lessons 15-19 (ask,
ACK, then the gap clock for the arbiter). With one master there's no gap. The
table routine runs in 14,910 clocks warm, against 22,214 in lesson 16.

CPUs built for this bus keep the pipeline full. A Cortex-M3 prefetches
instructions, so it knows the next fetch address before the current data
arrives. A pipeline needs a steady stream of known addresses, and a CPU built
around that idea is what the RISC-V lessons will build.

### Decoder and multiplexer: one clock apart

The decoder raises `HSEL` from the address in the **address phase**. The
data comes back in the **data phase**, so the multiplexer must pick the slave
that *was* addressed one phase ago. Its select is a register that moves on
when `HREADY` says the address phase was accepted (`bus/ahb_decoder.v`).
Wishbone needed none of this, because the address and the answer belonged to
the same handshake.

### The RAM and the write bypass

A read fits block RAM perfectly: the address enters the RAM on the edge that
ends the address phase, and the byte is there in the data phase. That gives
zero wait states.

A write is awkward. `HWDATA` comes a clock after the address, so the RAM
remembers the address and writes on the edge that ends the data phase. If the
**next** transfer reads the same address, that read enters the RAM on the
same edge and would get the old byte. A pipelined master does this (store,
then load), so `ram/ahb_ram.v` has a bypass that hands it the byte being
written. This 6502 master never triggers it (there's an IDLE in between), but
a slave has to work for any master.

## Bursts: the cache to the flash

A cache miss fetches its line as one burst, `HBURST = INCR8`: a NONSEQ, then
seven SEQ beats at consecutive addresses. Here the pipeline earns its keep.
The address of beat k+1 is already on the bus while the flash is still reading
beat k:

```
HTRANS   < NONSEQ >< SEQ ..................>< SEQ .........>  ...  < IDLE
HADDR    < L+0    >< L+1 ..................>< L+2 .........>
HREADY   ‾‾‾‾‾‾‾‾‾\______ (82 clocks) _____/‾\_ (16) ______/‾ ...
HRDATA                                     L+0             L+1
```

When the flash controller hands over a byte, the next address phase is right
there in the same clock. If it is SEQ at the next address, the controller
keeps CS# low and clocks in 8 more bits; otherwise it ends the command
(`flash/ahb_spiflash.v`). In lesson 16, Wishbone's `CTI` signal carried the
same information as a separate "more is coming" flag. In AHB, the next
address phase *is* the announcement.

Result: 202 clocks per 8-byte line, against 8 × 83 = 664 for single reads.

## APB: simple on purpose

Peripheral registers don't need pipelining or bursts. A UART takes a byte
about every 90 µs. APB is the cheapest bus that works: no pipelining, every
transfer two phases, one after the other.

```
clock       1         2          3
PSEL      __/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\______
PENABLE   ____________/‾‾‾‾‾‾‾‾‾\______
PADDR     ==< A                 >======
PWDATA    ==< D (a write)       >======
PRDATA                 < Q      >        sampled at the end of ACCESS
PREADY                 ‾‾‾‾‾‾‾‾‾          (low: wait states)
             SETUP      ACCESS
```

All a peripheral needs is one rule: "PSEL, PENABLE and PREADY are high: the
transfer happens on this edge." The UART writes its register, or does a
read's side effect (reading RBR takes the byte), on that edge. Its read data
is plain combinational logic from its registers. Compare `uart/apb_uart16550.v`
with lesson 16's Wishbone version: the register logic is the same, only the
bus edge changed.

The **bridge** (`bus/ahb2apb.v`) is an AHB slave on one side and the only APB
master on the other. It decodes `PSEL` for each peripheral, so the AHB
decoder sees all peripherals as one slave. An APB access costs the CPU **4
clocks**: the address phase, then SETUP, ACCESS, and one clock to hand the
byte back. That is twice a RAM access, but peripherals are rare: 5,762 of
79,541 transfers, mostly the UART status polls in `putc`.

## Wishbone, AHB-Lite, APB side by side

| | Wishbone classic | AHB-Lite | APB |
|---|---|---|---|
| Phases | one handshake: STB ... ACK | address, then data, overlapped | SETUP, then ACCESS |
| Best rate | 1 transfer per 2 clocks | 1 per clock (pipelined) | 1 per 2 clocks |
| Wait states | slave delays ACK | slave holds HREADYOUT low | slave holds PREADY low |
| Bursts | CTI / BTE | HBURST + HTRANS = SEQ | none |
| Masters | any number, arbiter | one (multi-layer: a matrix) | one: the bridge |
| Atomic RMW | CYC held | HMASTLOCK | none |
| Errors | ERR | HRESP (2-clock answer) | PSLVERR |
| Used for | open-source cores | the memory side of Cortex-M SoCs | their peripherals |

This lesson leaves out HRESP/PSLVERR (every access succeeds), HPROT
(privileged and cacheable attributes), and transfer sizes above a byte. AXI,
the next family member, splits reads and writes onto separate channels and
lets many transfers be in flight at once, out of order.

## How the testbench checks it

- **AHB system bus:** an address phase stays the same while HREADY is low;
  HWDATA stays put through a stretched write data phase; IDLE gets a
  zero-wait answer; at most one HSEL.
- **Private AHB:** every INCR8 burst is NONSEQ plus 7 SEQ at consecutive,
  line-aligned addresses, never interrupted by IDLE and never broken off.
- **APB:** SETUP before ACCESS; PADDR, PWRITE, PWDATA unchanged from SETUP
  to the end of ACCESS.
- **Timing per slave:** RAM and cache hits exactly 2 clocks, APB exactly 4,
  and a burst much cheaper than 8 single reads.
- **The data:** every byte from the flash path (cached or not) against the
  chip; the UART text; off > cold > warm.

| Planted bug | Caught by |
|---|---|
| `flash-no-burst`: the controller restarts the READ command for every SEQ beat | the burst costs more than 3 single reads |
| `burst-not-pipelined`: the cache waits for each byte before sending the next address | IDLE inside an INCR8 burst |
| `cache-wrong-byte`: the CPU's byte is caught from the wrong beat | flash read check, then a hang |
| `apb-no-setup`: the bridge raises PENABLE at once | ACCESS without SETUP |
| `apb-no-wait`: the bridge ends the AHB data phase before ACCESS | a hang: the CPU reads garbage |
| `ahb-no-idle`: the master issues NONSEQ in every clock, including data phases | a hang: every access runs twice |

The RAM bypass isn't covered: this master never reads right after a write.
Exercise 36 adds a master that does.

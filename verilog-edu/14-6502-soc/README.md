# 14-6502-soc: a 6502 system-on-chip on a Wishbone bus

The complete 6502 from `13-6502-full` becomes the master on a **Wishbone B4**
bus, with four slaves: RAM, a 320x200 1-bit framebuffer, an SPI flash
controller and a 16550-style UART. Each part has its own directory. The memory
map follows the Atari 800XL.

```
make            # assemble the firmware (if cc65 is installed), build, run, check
make wave       # open the bus signals in Surfer
make lint       # Verilator -Wall over the whole SoC
```

Output:

```
HELLO FROM THE 6502 SOC
FRAMEBUFFER: BORDER AND X DRAWN
PRESS A KEY:
GOT A
BYE

886617 clocks, 68732 instructions; 652410 clocks (73%) waiting for ACK
bus cycles: RAM 208184, framebuffer 20370, flash 5163, UART 490
screen: 1432 pixels set, saved to build/screen.pbm; preview (1 char = 8x8 pixels):
...
PASS
```

`build/screen.pbm` is the picture, a border and an X, read out through the
framebuffer's video port. `open build/screen.pbm` shows it on macOS; set
pixels show black, because PBM treats 1 as black.

## Parts

| Dir / file | What it is |
|---|---|
| `cpu/` | The 13 CPU, copied, plus a **RDY** input, and `cpu6502_wb.v`, which makes it a Wishbone master |
| `bus/wb_intercon.v` | The interconnect: an address decoder (out) and a data/ACK multiplexer (back) |
| `ram/wb_ram.v` | 40 KB of RAM with a synchronous read, like FPGA block RAM |
| `framebuffer/wb_framebuffer.v` | 8000 bytes, 40 per row, bit 7 = leftmost pixel; a second, read-only port for video |
| `flash/wb_spiflash.v` | Turns each bus read into an SPI flash READ command (about 82 clocks per byte) |
| `flash/spiflash_model.v` | The flash **chip**, for the testbench only (it sits on the board, not in the SoC) |
| `uart/wb_uart16550.v` | A UART with the 16550 register layout (8N1, no FIFOs), with a receive interrupt on IRQ |
| `soc.v` | Wires it all together. Its pins are the UART, the SPI bus and the video port |
| `firmware/` | 6502 assembly (`ca65`), the linker map (`soc.cfg`) and the built image `flash.hex` |
| `tb.v` | The board: flash chip, serial terminal, display; it checks the text and the picture |

## Memory map (Atari 800XL style)

| Address | Here | On the Atari |
|---|---|---|
| `$0000-$9FFF` | RAM: zero page, stack, code copied from flash | RAM |
| `$A000-$BF3F` | Framebuffer, 320x200x1 | RAM; the GRAPHICS 8 screen is kept up here |
| `$C000-$CFFF` | Flash | OS ROM |
| `$D000-$D7FF` | I/O; the UART is at `$D200` | GTIA `$D000`, POKEY `$D200` (serial I/O), PIA `$D300`, ANTIC `$D400` |
| `$D800-$FFFF` | Flash, with the vectors at `$FFFA-$FFFF` | OS ROM |

Anything else (`$BF40-$BFFF`, and the unused I/O pages) gets `$FF` from a
"default slave", so a stray access cannot hang the CPU.

## How the bus works

### The idea: one shared set of wires

Each part could have had its own wires to the CPU. A bus has one shared set
instead. The master (the CPU) drives the address, the write data and a write
flag. Each slave (memory or device) answers with read data and a **done**
signal. Two pieces of logic sit in the middle:

```
                     ADR, DAT (write), WE: broadcast to every slave
         +------------------------------+-----------+-----------+-----------+
         |                              v           v           v           v
    +----+---+  STB   +-----------+   RAM       FRAMEBUF      FLASH        UART
    |  6502  |------->|  decoder  |--stb-->     --stb-->     --stb-->     --stb-->
    | master |        |  (demux)  |
    |        |<-DAT---|  return   |<-dat,ack--  <-dat,ack--  <-dat,ack--  <-dat,ack--
    |        |<-ACK---|  mux      |
    +--------+        +-----------+
```

In signal-flow terms, the outbound path is a **fan-out** (one source drives
every input) plus a **demultiplexer** for the strobe. The return path is a
**multiplexer**. The same select signals steer both, so the answer always comes
from the slave the request went to.

### The signals (Wishbone B4 "classic")

| Signal | Direction | Meaning |
|---|---|---|
| `CYC` | master -> | "I own the bus, a transfer cycle is in progress" |
| `STB` | master -> | "the request on ADR/DAT/WE is valid now" (strobe) |
| `ADR` | master -> | address, 16 bits |
| `WE` | master -> | 1 = write, 0 = read |
| `DAT_O` | master -> | write data, 8 bits |
| `DAT_I` | -> master | read data, 8 bits |
| `ACK` | -> master | "done": for a read the data on DAT_I is valid; for a write the data has been taken |

That is the whole protocol. The master raises STB and **holds** every request
signal steady. The slave raises ACK when it has finished, and the transfer
completes on the clock edge where STB and ACK are both high. The bus makes no
assumption about how long a slave takes. A fast slave answers in one clock; the
flash takes about 82. This is the same **valid/ready** handshake used between
stages of a DSP pipeline: the producer holds its sample until the consumer
signals that it has taken it.

The Wishbone standard has more signals, which this SoC leaves out:

- `SEL`: byte lanes. It isn't needed, because the bus is 8 bits wide.
- `ERR` and `RTY`: error and retry. A full system would answer with `ERR`
  where this SoC uses the default slave.
- `CTI` and `BTE`: burst transfers.
- `LOCK`: atomic read-modify-write.
- Pipelined mode with `STALL`.

These are what bigger systems use, and they are why AXI exists. The
classic-cycle subset here is still a correct Wishbone implementation.

### Step 1: the decoder picks one slave

`bus/wb_intercon.v` compares the address against the memory map and raises the
`stb` of exactly one slave:

```verilog
wire req       = m_cyc & m_stb;
wire sel_ram   = (m_adr <  16'hA000);
wire sel_fb    = (m_adr >= 16'hA000) && (m_adr < 16'hBF40);
wire sel_io    = (m_adr >= 16'hD000) && (m_adr < 16'hD800);
wire sel_flash = (m_adr >= 16'hC000) && !sel_io;
wire sel_uart  = (m_adr[15:8] == 8'hD2);

assign ram_stb = req & sel_ram;       // ...one per slave
```

This is **chip-select logic**. On the real Atari it is a PLA and a few 74-series
gates: the high address bits choose which chip's `/CS` goes low. Every slave
sees the same address and data wires, but only the selected one sees STB, so
only that one acts.

Each slave gets only the **low address bits** it needs, which is the address
inside the slave:

- RAM: all 16 bits.
- Framebuffer: 13 bits. `$A000` is a multiple of 8 KB, so `adr[12:0]` is
  already the offset.
- Flash: 14 bits, because `$C000-$FFFF` is 16 KB.
- UART: 3 bits, for 8 registers. `$D200-$D2FF` all reach it, so each register
  appears 32 times. Real hardware does this too; it is called
  "incomplete decoding".

### Step 2: the return mux picks the answer

All four slaves drive their own read data and ACK. The interconnect passes the
selected slave's pair back to the CPU:

```verilog
if (sel_ram)        begin m_dat_o = ram_dat;   m_ack = ram_ack;   end
else if (sel_fb)    begin m_dat_o = fb_dat;    m_ack = fb_ack;    end
...
```

Inside a chip, a mux replaces the **tri-state** bus of a circuit board. On the
Atari's board every chip drives the same 8 data wires, and the chip select
decides which one switches its output drivers on. Inside an FPGA or ASIC,
internal tri-states are avoided, so there is one output per slave and a mux,
but it serves the same purpose.

### Step 3: the slave answers (the handshake in time)

Every slave here except the flash uses the same three lines:

```verilog
always @(posedge clk) begin
    wb_ack_o <= wb_stb_i & ~wb_ack_o;               // answer one clock after STB, then drop
    if (wb_stb_i & ~wb_ack_o) begin
        if (wb_we_i) mem[wb_adr_i] <= wb_dat_i;     // write: on the edge that raises ACK
        wb_dat_o <= mem[wb_adr_i];                  // read: registered, like block RAM
    end
end
```

A read from RAM followed by the next read:

```
clock edge:      1       2       3       4       5
                 |       |       |       |       |
ADR     ====<  A1                ><  A2                >====
STB     ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾
ACK     _________/‾‾‾‾‾‾‾\_______________/‾‾‾‾‾‾‾\_______
DAT_I   =========<  D1   >===============<  D2   >=======
                 ^       ^
                 |       CPU sees ACK = RDY = 1: it takes D1 and puts out A2
                 RAM sees STB: it latches D1 and raises ACK
```

At edge 1, the RAM sees its STB and registers the data. ACK and D1 appear just
after the edge. Between edges 1 and 2, the CPU sees ACK = 1 and the right data.
At edge 2, the CPU completes its cycle and moves to A2, and the RAM drops ACK
(the `~wb_ack_o` term). That gap stops a slave from answering the **next**
request with a stale ACK.

So with these slaves **every 6502 cycle costs 2 clocks**: one to ask and one to
answer. That is the 73 % waiting in the statistics. A slave that answers in the
same clock (a combinational ACK) would halve it; that is exercise 19 in the
course README.

### Step 4: the CPU waits (RDY)

The 6502 was not built for a handshake: its memory has to answer within one
clock, with no wait. Lesson 13 assumed exactly that. The real chip does have a
**RDY** pin: pull it low and the CPU stops where it is. The Atari's ANTIC uses
it to halt the CPU while it reads screen memory.

Here ACK drives RDY directly (`cpu/cpu6502_wb.v`). In `cpu/cpu6502.v` a low RDY
clears every load and step enable in the control unit and holds the state:

```verilog
if (!rdy) begin
    pc_inc = 1'b0;  load_a = 1'b0;  ...  p_mask = 8'd0;
    next = state;
end
```

The address and write data are outputs of registers and of the state, so they
stay still too. That is exactly what Wishbone requires: the request is held
until ACK. In clocked-system terms, RDY is a **clock enable** for the whole
CPU. (The NMOS 6502's RDY freezes reads only; this one freezes writes too, as
the 65C02's does.)

The master side is otherwise trivial. The 6502 uses the bus on every clock,
including dummy reads, so CYC and STB are simply held high out of reset:

```verilog
assign wb_cyc_o = ~rst;
assign wb_stb_o = ~rst;
```

### A slow slave: the SPI flash

The flash shows why the handshake matters. A flash chip on a board is serial:
four wires (CS#, SCK, MOSI, MISO) instead of 16 address and 8 data lines. To
read one byte, the controller sends a command and an address, then clocks the
data back:

```
CS#   ‾‾\____________________________________________________/‾‾
SCK   ____/‾\_/‾\_/‾\_ ... _/‾\_/‾\_ ... _/‾\_/‾\_ ... _/‾\_______
MOSI     [ 03h = READ, 8 bits ][ address, 24 bits ][  ignored  ]
MISO                                               [ data byte ]
```

That is 40 SPI clocks at clk/2, about 82 system clocks. All that time the
controller keeps ACK low and the CPU is frozen on RDY. The bus doesn't need to
know about this: it just waits longer for ACK. The flash is still slow, so the
firmware does what real systems do: at reset it **copies its program from
flash into RAM** and runs it there (`BOOT` and `MAIN` in `firmware.s`). Of the
886k clocks in the run, about 430k are spent on the 5163 flash reads.

### Writes

A write is the same handshake with WE = 1 and the data on DAT_O. The slave
takes the data on the edge where it raises ACK. The flash ignores writes but
still ACKs, so the CPU never hangs. Programming flash takes more SPI commands
(write enable, page program, wait for busy).

### Interrupts are not on the bus

IRQ is a separate wire from the UART straight to the CPU. The bus carries only
transfers the CPU starts. A device that needs attention raises its line; the
CPU finishes its instruction, pushes PC and P, and jumps through `$FFFE`. Then
the interrupt handler **reads** the UART over the bus, which clears the
request.

## Firmware

`firmware/firmware.s` assembles with `ca65` and links with `ld65` using
`soc.cfg`, which describes the memory map. The result is the 16 KB flash image.
`make` rebuilds `flash.hex` when cc65 is installed (`brew install cc65`);
otherwise it uses the committed one.

1. Reset vector -> `BOOT` (in flash): set SP, copy `MAIN` from flash `$E000` to RAM `$0800`.
2. Set the UART to 115200 8N1. The clock is 1.8432 MHz, the classic UART crystal, so the divisor is 1.
3. Print a greeting, clear the framebuffer, draw the border and the X (`plot` sets one pixel).
4. Enable the UART receive interrupt, `CLI`, print the prompt, and wait for the IRQ handler to store a key.
5. Print the key and halt (`JMP` to itself, which the testbench detects).

## Comparison with industry buses

| Bus | From | Fits a project like this? |
|---|---|---|
| **Wishbone B4** | OpenCores, open | Yes: simplest handshake, used in open-source SoCs (LiteX, many FPGA cores) |
| AMBA APB | Arm | Peripherals only; two phases per transfer; normally behind AHB or AXI with a bridge |
| AMBA AHB-Lite | Arm | Cortex-M system bus; pipelined (the address of the next transfer overlaps the data of this one) |
| AXI4-Lite | Arm | Today's standard in FPGAs; 5 independent channels, each with valid/ready |
| Avalon-MM | Intel | Similar to Wishbone, with `waitrequest` instead of ACK |

The idea is the same in all of them: a request held until the slave signals it
is done. Once Wishbone is clear, APB is two states of the same thing, and AXI is
the same handshake split into separate address, data and response channels.

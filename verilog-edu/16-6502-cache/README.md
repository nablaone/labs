# 16-6502-cache: running from flash through a cache

In lessons 14 and 15 the firmware copied itself from the SPI flash into RAM at
boot, because a flash byte costs about 85 clocks and a RAM byte 3. Here the code
stays in flash and runs there ("execute in place"), and a small **cache**
between the bus and the flash controller keeps the recently used parts close.
A miss reads a whole line in one **burst**, using Wishbone's `CTI` signal.

```
make            # assemble the firmware (if cc65 is installed), build, run, check (~55 s)
make wave
make lint
```

```
HELLO FROM THE 6502 SOC
CACHE HITS $45BF MISSES $001A
VIDEO: BORDER AND X ON SCREEN
...
row table: cache off 491030 clocks, cold 23516, warm 22214 (22.1x faster than off)
flash: 6471 single reads, 83 clocks each; 85 line fills (8-byte bursts), 216 clocks each = 27 per byte
...
PASS
```

The firmware runs one routine (building the 200-entry row table) three times:
with the cache **off**, then **cold** (just flushed), then **warm**. It writes
the cache's `CTRL` register before and after each run, and the testbench uses
those writes to time them. The cache makes the routine 22 times faster.

## What changed from 15

| | 15-6502-dma | 16-6502-cache |
|---|---|---|
| Code | copied from flash to RAM at boot | runs in flash |
| Flash path | bus -> SPI controller | bus -> **cache** -> private bus -> SPI controller |
| SPI controller | one byte per READ command | **bursts**: keeps reading while `CTI` says more follows |
| New registers | | `$D500`: cache control and hit/miss counters |

| Dir / file | What it is |
|---|---|
| `cache/wb_cache.v` | The cache: a slave on the system bus, a master on a private bus to the flash controller |
| `cache/model.go` | The same cache as a Go program (`go run cache/model.go`): hits, misses, and a conflict between code 256 bytes apart |
| `flash/wb_spiflash.v` | The controller, now with `CYC` and `CTI` inputs for bursts |
| `firmware/` | No copy loop; the linker places all code in flash (`CODE` at `$E000`) |
| the rest | As in 15 |

## The cache

### Why it works: locality

A program mostly runs forward through nearby bytes, and it runs the same loops
over and over. So a byte just used, or the byte next to it, is very likely
needed again soon. A cache keeps a copy of those bytes in fast memory. When it
is right (a **hit**) the CPU waits 3 clocks instead of 85.

### Organization: direct-mapped, 32 lines of 8 bytes

The cache holds 256 bytes, as 32 **lines** of 8 bytes. A line is always a
whole aligned 8-byte block of flash. The 14-bit flash address is cut into
three fields:

```
 13          8 7        3 2    0
+-------------+----------+------+
|  tag (6)    | line (5) | byte |
+-------------+----------+------+
```

- **line** picks which of the 32 lines this address can live in. There is only
  one possibility, which is what "direct-mapped" means.
- **tag** is stored next to each line and says which part of flash the line
  currently holds. Many flash blocks share a line (64 of them), so the tag
  tells them apart.
- **byte** picks one of the 8 bytes in the line.

In signal-processing terms, the line field is a hash and the tag resolves the
collisions.

```verilog
wire hit = valid[a_line] && tags[a_line] == a_tag;
```

That single comparator is the heart of every cache.

### The same in Go

`cache/model.go` is the cache as software, useful for checking the reasoning
before the Verilog:

```go
tag, index, offset := split(addr)
l := &c.lines[index]                 // no search: the index *is* the location
if l.valid && l.tag == tag {         // hit
    return l.data[offset]
}
c.flash.ReadBurst(addr&^7, l.data[:]) // miss: fetch the whole line
l.valid, l.tag = true, tag
```

```
go run cache/model.go
$2123 -> tag $21, line 4, byte 3
cache off                          hits     0  misses    0  flash clocks  332000
cold: first pass                   hits    35  misses    5  flash clocks    1000
warm: the other 99 passes          hits  3960  misses    0  flash clocks       0
conflict: $2100 and $2200 in turn  hits  1400  misses  200  flash clocks   40000
no conflict: $2100 and $2208       hits  1598  misses    2  flash clocks     400
```

The last two lines are the weak spot of direct mapping, explained below: two
pieces of code 256 bytes apart share a line and evict each other on every
visit.

### Hit and miss

- **Hit**: answer from the cache's own memory in one clock, exactly like the
  RAM.
- **Miss**: mark the line invalid, store the new tag, and read the whole
  8-byte block from flash in one burst into the line. Then mark it valid and
  go back to idle. The CPU's request is still waiting (no ACK yet), so on the
  next clock it is a hit.

A miss fetches 8 bytes for the price of about 2.5 single reads, and the other 7
are usually needed next. In this run the firmware saw 17,855 hits and 26
misses, a hit rate of 99.85 %.

**Cold** versus **warm**: a cold cache has to miss once per line it touches.
The row-table routine is small (a few lines), so the cold run is only about
1,300 clocks slower than the warm one. A routine that doesn't fit in 256
bytes, or two routines whose code lands in the same lines, would keep throwing
each other out. Those are **conflict misses**, the weakness of the
direct-mapped design; exercise 25 makes it 2-way.

### No coherence problem (yet)

The cache only ever holds copies of flash, and nothing writes the flash, so a
copy can never become stale. If the firmware programmed the flash, it would
have to **flush** the cache afterwards (`CTRL` bit 1). In multi-CPU systems
where caches hold copies of RAM, keeping copies consistent is the hard part:
**cache coherence**.

## Bursts: CTI

A flash READ command costs 32 SPI clocks for the command and address, then 8
per data byte. After that the chip simply keeps sending the next byte for as
long as CS# stays low. A single read pays the 32-clock overhead for every byte;
a burst pays it once per line.

The master tells the slave that a burst is in progress with Wishbone B4's
**CTI** (Cycle Type Identifier), sent with every transfer:

| CTI | Meaning |
|---|---|
| `000` | classic: a single transfer |
| `010` | incrementing burst: another transfer at address + 1 follows |
| `111` | end of burst: this is the last transfer |

The cache sends `010` for bytes 0-6 of a line and `111` for byte 7. The
controller:

```verilog
DONE: begin
    wb_ack_o <= 1'b1;
    if (wb_cti_i == CTI_INCR) state <= HOLD;              // more to come: keep CS# low
    else begin spi_cs_n <= 1'b1; state <= IDLE; end
end
HOLD:                                                     // wait for the next transfer
    if (!wb_cyc_i) begin spi_cs_n <= 1'b1; state <= IDLE; end   // master gave up
    else if (req) begin bits <= 6'd8; state <= SHIFT; end      // just 8 more bits
```

```
CS#   ‾‾\_____________________________________________________________________/‾‾
MOSI     [ 03h ][ address ]
MISO                       [byte 0][byte 1][byte 2] ... [byte 7]
CTI                         010     010     010          111
```

The run measured it: a single read costs **83 clocks per byte**, and a line
fill costs **216 clocks for 8 bytes, 27 per byte**. CTI is only a hint: a
slave that ignores it just answers each transfer separately, which is still
correct, only slower. This is how Wishbone keeps simple and fast slaves
compatible.

## Reading a 16-bit counter on an 8-bit CPU

The hit counter is 16 bits wide, and the CPU reads it one byte at a time. It
keeps counting between the two reads, and the CPU's own instruction fetches
count too. If the low byte rolls over from `$FF` to `$00` between the two
reads, the CPU sees a value 256 off.

The standard fix, used for example by the AVR microcontrollers' 16-bit timers:
**reading the low byte latches the high byte**. The firmware reads low then high and
always gets one consistent value:

```verilog
3'd1: begin wbr_dat_o <= hits[7:0];   hits_hi <= hits[15:8]; end
3'd2: wbr_dat_o <= hits_hi;
```

## Registers ($D500)

| Offset | Name | |
|---|---|---|
| 0 | `CTRL` | bit 0: enable; write bit 1 = 1: flush (all lines invalid); write bit 2 = 1: clear the counters |
| 1, 2 | `HITS` | 16-bit hit counter, read the low byte first |
| 3, 4 | `MISS` | 16-bit miss counter, read the low byte first |

At reset the cache is off: every read goes straight to flash, as in lesson 14.

## How the testbench checks it

Everything from 15 still runs (UART text, VGA timing, every screen pixel,
atomic RMW, bus protocol). New:

- **Every byte the cache returns is compared with the flash chip's contents.**
  A cache can be fast and wrong; this is the check that matters.
- The three runs must get faster: off > cold > warm.
- A line fill must cost far less than 8 single reads, i.e. the burst works.
- The counters the firmware prints must be the values the counters held when
  it read them.

| Planted bug | Caught by |
|---|---|
| `no-tag`: hit if the line is valid, whatever its tag | wrong byte from the cache |
| `fill-offset`: each byte stored one place off | wrong byte from the cache |
| `burst-recmd`: the controller reads 16 bits for the next burst byte | wrong byte from the cache |
| `no-burst`: the cache sends CTI = classic | the fill-cost check |
| `never-valid`: a filled line is never marked valid | timeout: misses for ever |

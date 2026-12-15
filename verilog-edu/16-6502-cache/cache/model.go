// A model of cache/wb_cache.v in Go: a direct-mapped read cache in front of
// SPI flash. Same sizes, same address split, same hit/miss/fill steps; the
// flash is charged what it costs in the simulation (83 clocks a single read,
// one command + 8 SPI clocks a byte for a burst).
//
//	go run cache/model.go
//
// The difference from the hardware: here split, lookup, compare and select
// run one after another; in wb_cache.v they are one combinational path, all
// in the same clock. Only a miss takes time, because the flash is slow.
package main

import "fmt"

const (
	lineBytes = 8  // bytes per line      -> 3 "byte" bits
	numLines  = 32 // lines in the cache  -> 5 "line" bits
	// the rest of the 14-bit flash address is the tag: 14 - 5 - 3 = 6 bits
)

// Flash is the slow memory behind the cache (the SPI flash chip).
type Flash struct {
	mem    [16384]byte
	clocks int // time spent waiting for it
}

// ReadSingle is a single READ command: 32 bits of command + address, 8 of data.
func (f *Flash) ReadSingle(addr uint16) byte {
	f.clocks += 83
	return f.mem[addr]
}

// ReadBurst reads n bytes with one command: CS# stays low and the chip
// keeps sending the next byte (Wishbone CTI = incrementing burst).
func (f *Flash) ReadBurst(addr uint16, dst []byte) {
	f.clocks += 2*32 + 2*8*len(dst) + 8 // command once, then 8 SPI clocks a byte
	copy(dst, f.mem[addr:])
}

// line is one entry of the cache: the "bucket" of the hash map.
type line struct {
	valid bool
	tag   uint16
	data  [lineBytes]byte
}

// Cache is the hardware: 32 lines, a tag comparator, counters.
type Cache struct {
	lines        [numLines]line
	flash        *Flash
	enable       bool
	hits, misses int
}

// split cuts a 14-bit flash address into the three fields - in hardware
// this is not computation at all, just which wires go where.
//
//	 13          8 7        3 2    0
//	+-------------+----------+------+
//	|  tag (6)    | line (5) | byte |
//	+-------------+----------+------+
func split(addr uint16) (tag, index, offset uint16) {
	offset = addr & (lineBytes - 1)             // bits 2..0
	index = (addr / lineBytes) & (numLines - 1) // bits 7..3
	tag = addr / (lineBytes * numLines)         // bits 13..8
	return
}

// Read is what happens when the CPU reads the flash region.
func (c *Cache) Read(addr uint16) byte {
	if !c.enable { // state PASS: straight to flash, one byte
		return c.flash.ReadSingle(addr)
	}
	tag, index, offset := split(addr)
	l := &c.lines[index] // no search: the index *is* the location

	if l.valid && l.tag == tag { // the comparator: hit
		c.hits++
		return l.data[offset]
	}

	// miss (state FILL): whatever the line held is simply forgotten -
	// flash still has it. Fetch the whole aligned 8-byte block in one burst.
	c.misses++
	l.valid = false
	l.tag = tag
	c.flash.ReadBurst(addr&^(lineBytes-1), l.data[:])
	l.valid = true
	return l.data[offset] // in hardware: back to IDLE, the waiting request now hits
}

// Flush is CTRL bit 1: all lines invalid. Data and tags are left as they are;
// without the valid bit they can never match.
func (c *Cache) Flush() {
	for i := range c.lines {
		c.lines[i].valid = false
	}
}

// run "executes" n bytes of code starting at addr, `times` times over -
// a loop, as far as the cache is concerned.
func run(c *Cache, addr uint16, n, times int) {
	for t := 0; t < times; t++ {
		for i := 0; i < n; i++ {
			c.Read(addr + uint16(i))
		}
	}
}

func report(name string, c *Cache) {
	fmt.Printf("%-34s hits %5d  misses %4d  flash clocks %7d\n",
		name, c.hits, c.misses, c.flash.clocks)
	c.hits, c.misses, c.flash.clocks = 0, 0, 0
}

func main() {
	flash := &Flash{}
	for i := range flash.mem {
		flash.mem[i] = byte(i * 7) // something recognizable
	}
	c := &Cache{flash: flash}

	tag, index, offset := split(0x2123) // CPU address $E123
	fmt.Printf("$2123 -> tag $%02X, line %d, byte %d\n\n", tag, index, offset)

	// a 40-byte loop, run 100 times
	run(c, 0x2100, 40, 100)
	report("cache off", c)

	c.enable = true
	c.Flush()
	run(c, 0x2100, 40, 1)
	report("cold: first pass", c)
	run(c, 0x2100, 40, 99)
	report("warm: the other 99 passes", c)

	// two pieces of code 256 bytes apart: same line numbers, different tags
	tagA, lineA, _ := split(0x2100)
	tagB, lineB, _ := split(0x2200)
	fmt.Printf("\n$2100: tag $%02X line %d;  $2200: tag $%02X line %d\n", tagA, lineA, tagB, lineB)
	c.Flush()
	for t := 0; t < 100; t++ { // a loop that calls a routine 256 bytes away
		run(c, 0x2100, 8, 1)
		run(c, 0x2200, 8, 1)
	}
	report("conflict: $2100 and $2200 in turn", c)

	// the same, 264 bytes apart: different lines, no conflict
	c.Flush()
	for t := 0; t < 100; t++ {
		run(c, 0x2100, 8, 1)
		run(c, 0x2208, 8, 1)
	}
	report("no conflict: $2100 and $2208", c)
}

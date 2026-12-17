# 24-vectors: buses

**Goal:** make all 1,280 checks pass (256 values of `x` × 5 outputs) with five
`assign` lines in `vectors.v`.

## The idea

A **vector** is a bundle of wires with one name: `wire [7:0] x` is 8 wires,
`x[7]` down to `x[0]`, a bus. Most of what hardware does to buses is
**rewiring**: taking some wires, putting them in a different order, copying
one to several places. None of it costs a gate; it's just where the wires
go, like a patch bay.

```
x:        [7][6][5][4][3][2][1][0]
x[7:4]:   [7][6][5][4]                  a slice: 4 of the wires
{x[3:0], x[7:4]}:  [3][2][1][0][7][6][5][4]   two slices joined: the nibbles swapped
```

Two of the outputs do more than rewiring:

- **Sign extension.** In two's complement the top bit is the sign: `1011_0010`
  is -78. To make it a 16-bit number with the same value, fill the new upper
  bits with copies of the sign bit. A negative number gets ones, a positive
  one zeros. This is what a CPU does when it loads a signed byte into a wider
  register.
- **Parity.** XOR all the bits together: the result is 1 when the count of
  ones is odd. A tree of XOR gates. Serial links and memories use it to spot
  a flipped bit.

## What you write

```verilog
    // ---- TODO: your code starts here ----
    assign hi       = 4'd0;
    assign swapped  = 8'd0;
    assign reversed = 8'd0;
    assign sext     = 16'd0;
    assign parity   = 1'b0;
    // ---- your code ends here ----
```

## Syntax you need

```verilog
x[3]               one wire of the bus
x[7:4]             a slice: wires 7 down to 4, a 4-bit bus
{a, b, c}          concatenation: join buses (or single wires) into a wider one, a on the left
{4{x[7]}}          replication: x[7] four times, a 4-bit bus
^x                 reduction XOR: all bits of x XORed into one bit (also &x, |x)
8'd0, 4'b1011      constants: width, then 'd decimal, 'b binary, 'h hex
```

## Run it

```
make            # FAIL now, PASS when you're done
make wave       # x counts 0..255; watch the outputs follow
```

<details>
<summary>Hint: reversed</summary>

There is no "reverse" operator. Concatenate the eight single wires in the
opposite order: `{x[0], x[1], ...}`.
</details>

<details>
<summary>Hint: sext</summary>

The upper 8 bits are 8 copies of `x[7]` (replication), and the lower 8 bits
are `x`. Join them with `{ }`.
</details>

## Then

Look at the widths in the test's failure messages, then try a mistake on
purpose: `assign hi = x;` (8 bits into 4). Run `make` and `make lint`. The
simulator silently keeps the lower 4 bits; Verilator warns about the width.
Width mismatches are one of the most common Verilog bugs, and lint finds them.

Next: **25-mux4-case**, choosing among four with `case`.

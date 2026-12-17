# 32-seven-segment: a lookup table

**Goal:** make all 16 checks pass with a `case` that gives each hex digit its
segment pattern. The test draws your digits, so you can see them.

## The idea

A seven-segment display is seven LEDs arranged as an 8. Lighting the right
ones draws a digit. The decoder is a **lookup table**: 16 possible inputs,
each with a fixed 7-bit answer. There's nothing to compute. You write down
the table, and the tool turns it into gates (or, in an FPGA, into the small
lookup-table memories that FPGAs are literally made of).

```
  a                 0        1        2        3        4 ...
 ---                _                 _        _
f| |b              | |        |       _|       _|      |_|
 -g-               |_|        |      |_        _|        |
e| |c
 ---           gfedcba:
  d            0111111  0000110  1011011  1001111  1100110 ...
```

The pattern for a digit is the segments that are lit, written as bits
`g f e d c b a`, with `a` at the right (bit 0). For **0**, every segment but
the middle one (g) is lit: `0111111`.

## What you write

```verilog
    always @(*) begin
        // ---- TODO: your code starts here ----
        seg = 7'b0000000;
        // ---- your code ends here ----
    end
```

A `case (hex)` with 16 lines. Work each pattern out from the drawing; the
test shows you any digit you get wrong, drawn next to the right one.

## Syntax you need

```verilog
case (hex)
    4'h0: seg = 7'b0111111;
    4'h1: seg = ...;
    ...
    4'hF: seg = ...;
endcase
```

`4'hA` is the 4-bit value ten, in hex. The underscore is allowed inside
numbers for readability: `7'b011_1111`.

## Run it

```
make            # FAIL now, PASS when you're done
```

With your decoder done, the test ends with:

```
your decoder shows:
 _       _   _       _   _   _   _   _   _       _       _   _  
| |   |  _|  _| |_| |_  |_    | |_| |_| |_| |_  |    _| |_  |_  
|_|   | |_   _|   |  _| |_|   | |_|  _| | | |_| |_  |_| |_  |   
```

<details>
<summary>Hint: a way to work</summary>

Do 0 and 1 first and run the test: it confirms you have the bit order right
(`a` is bit 0, on the right). Then the rest.
</details>

## Then

Real displays are often **active low**: a segment lights when its pin is
driven to 0 (common-anode LEDs). You don't need to rewrite the table: put
`~` in front of the result. Where would you do that so the table stays as it
is?

Next: **33-dff**, the first circuit with memory.

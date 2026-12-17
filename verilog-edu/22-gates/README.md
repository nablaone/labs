# 22-gates: logic gates

**Goal:** make all 20 checks pass by writing five `assign` lines in `gates.v`,
using only `&`, `|`, `^`, `~`.

## The idea

A gate is the smallest piece of combinational logic: the output depends only
on the inputs, right now, with no memory. In Verilog you don't place gates,
you write the **equation**, and the synthesis tool picks the gates.

`assign` describes a permanent connection, not a step in a program. Think of
it as soldering: `assign y = a & b;` means the wire `y` is always driven by an
AND of `a` and `b`. Change `a`, and `y` follows (after the gate delay, which
simulation ignores). The order of `assign` lines doesn't matter; they all hold
at once.

| a | b | AND | OR | XOR | NAND | NOT a |
|---|---|---|---|---|---|---|
| 0 | 0 | 0 | 0 | 0 | 1 | 1 |
| 0 | 1 | 0 | 1 | 1 | 1 | 1 |
| 1 | 0 | 0 | 1 | 1 | 1 | 0 |
| 1 | 1 | 1 | 1 | 0 | 0 | 0 |

## What you write

In `gates.v`, replace each `1'b0` between the TODO markers:

```verilog
    // ---- TODO: your code starts here ----
    assign y_and  = 1'b0;
    ...
    // ---- your code ends here ----
```

## Syntax you need

```verilog
assign y = <expression>;      // y is driven by the expression, always
a & b       a | b       a ^ b       ~a       ~(a | b)
1'b0, 1'b1                    // constants: 1 bit, binary, value 0 / 1
```

## Run it

```
make            # runs the test: FAIL now, PASS when you're done
make wave       # see a, b and the outputs as waveforms
```

Before you start, the test prints which checks fail:

```
FAIL: a=0 b=0 -> y_nand expected 1, got 0
...
FAIL: 11 of 20 checks wrong
```

<details>
<summary>Hint: NAND</summary>

NAND is NOT applied to the result of AND. Parentheses decide what `~` applies to.
</details>

## Then

Try writing XOR with only `&`, `|` and `~` (XOR is 1 when "a and not b" or
"not a and b"). The test still passes. That is what synthesis does with every
expression: it reduces everything to the gates the chip has.

Next: **23-mux2**, choosing between two inputs.

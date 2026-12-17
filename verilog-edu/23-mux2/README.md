# 23-mux2: a 2:1 multiplexer

**Goal:** make all 8 checks pass with one `assign` line in `mux2.v`.

## The idea

A multiplexer is a switch controlled by a signal: `sel` picks which input
goes through to the output.

```
        +-----+
  a --->|0    |
        |  MUX|---> y
  b --->|1    |
        +--^--+
           sel
```

It is the most common block in digital hardware. Every "if" in a design
becomes a mux. A register that loads or holds is a mux in front of a
flip-flop. A bus that picks which device answers is a mux. In audio terms it's
an A/B switch: no mixing, just one input or the other.

## What you write

```verilog
    // ---- TODO: your code starts here ----
    assign y = 1'b0;
    // ---- your code ends here ----
```

## Syntax you need

```verilog
condition ? value_if_true : value_if_false
```

The condition is a signal: 1 means true, 0 means false. The whole thing is an
expression, so it can stand on the right side of an `assign`.

## Run it

```
make            # FAIL now, PASS when you're done
make wave
```

<details>
<summary>Hint</summary>

Read the comment at the top of `mux2.v` again: when `sel` is 1 you want `b`.
</details>

## Then

Write the same mux with only gates: `y` is "a when not sel" OR "b when sel".
That's `(a & ~sel) | (b & sel)`. The test passes either way, because both are
the same circuit.

Next: **24-vectors**, many wires at once.

# 29-ripple-adder: building from parts

**Goal:** make all 512 checks pass by **instantiating** `full_adder` four times
in `ripple_adder4.v` and wiring them together. No `+`.

## The idea

So far every module was a single piece. Real designs are built from parts:
a module places other modules inside it and connects them with wires, like
placing chips on a board and routing the traces. This is **instantiation**.

A 4-bit adder is four full adders, one per column, the carry of each going
into the next (the drawing at the top of `ripple_adder4.v`). The carry
"ripples" from right to left through the chain, so it's called a
**ripple-carry adder**. It's the simplest adder, and the slowest: the top bit
waits for the carry to pass through every column before it. Faster adders
(carry-lookahead) compute the carries in parallel, with more gates.

## Syntax you need

An instance: the module's name, a name for this copy, and a list of
connections, `.port(wire)`:

```verilog
full_adder fa0 (.a(a[0]), .b(b[0]), .cin(cin), .sum(sum[0]), .cout(c1));
```

Read it as: "a `full_adder` called `fa0`; its port `a` is connected to wire
`a[0]`, its port `cout` to wire `c1`", and so on. The order of the
connections doesn't matter, only the names. Each instance needs its own name
(`fa0`, `fa1`, …), and that is how it shows up in the waveform viewer.

Wires that connect parts inside the module are declared with `wire`.
`c1, c2, c3` are already there.

## What you write

```verilog
    // ---- TODO: your code starts here ----
    // replace these two lines with four full_adder instances
    assign sum  = 4'd0;
    assign cout = 1'b0;
    // ---- your code ends here ----
```

Delete the two `assign` lines: the instances drive `sum` and `cout` now.
(Driving the same wire from an `assign` and an instance is a conflict, and the
simulator shows `x`.)

## Run it

```
make            # FAIL now, PASS when you're done
make wave       # open fa0..fa3 in the viewer: each instance is its own scope
make lint
```

<details>
<summary>Hint: the carries</summary>

fa0 takes `cin` and gives `c1`; fa1 takes `c1` and gives `c2`; fa2 takes `c2`
and gives `c3`; fa3 takes `c3` and gives `cout`.
</details>

## Then

In the waveform, add `fa0.cout`, `fa1.cout`, `fa2.cout`, `fa3.cout`. The
simulation has no gate delays, so they change all at once. In a real chip,
each would change a little after the one before: the ripple. An 8-bit adder
made this way would need eight instances and seven carry wires, and a 32-bit
one 32 and 31. Writing those by hand is the problem exercise 30 solves.

Next: **30-generate-adder**, any width, with `generate`.

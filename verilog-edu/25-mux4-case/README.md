# 25-mux4-case: choosing among four, with `case`

**Goal:** make all 260 checks pass by writing a `case` statement inside the
`always @(*)` block in `mux4.v`.

## The idea

The same job as exercise 23, a selector switch, now with four 8-bit inputs.
With `? :` it would need three nested conditions. For "pick one of N by
number", Verilog has `case`, which reads like the truth table:

```
sel | y
----+---
 0  | a
 1  | b
 2  | c
 3  | d
```

`case` only exists inside an `always` block. `always @(*)` means "whenever
any input changes, recompute". It is still combinational logic, no clock and
no memory: the `@(*)` makes the block behave like an `assign`, just written
as statements. The output it drives must be declared `reg` (a Verilog rule
about where it's assigned, not about hardware), and it's assigned with `=`.

## What you write

```verilog
    always @(*) begin
        // ---- TODO: your code starts here ----
        y = 8'd0;
        // ---- your code ends here ----
    end
```

## Syntax you need

```verilog
case (selector)
    2'd0: y = something;
    2'd1: y = something_else;
    ...
    default: y = ...;          // every value not listed above
endcase
```

Each branch is one statement (or several between `begin` and `end`). Inside
`always @(*)`, assign with `=` (blocking).

## Run it

Before you start, the test shows `got xx` (unknown), not `00`. An
`always @(*)` block runs when one of the signals it **reads** changes, and the
skeleton reads none: `y = ...0;` is a constant. So the block never runs, and
`y` is never assigned. Once your code reads `sel` and the inputs, it runs.

```
make            # FAIL now, PASS when you're done
make wave
```

<details>
<summary>Hint: is default needed?</summary>

`sel` is 2 bits wide, so 0-3 covers every value, and the last branch could be
`2'd3:` or `default:`. Writing `default` anyway is a good habit: it
guarantees that `y` gets a value whatever `sel` is. Exercise 26 shows why
that matters.
</details>

## Then

The last checks in the test change the data while `sel` stays the same. A
common mistake is `always @(sel)` instead of `always @(*)`: then the block
reruns only when `sel` changes, and `y` keeps an old value of the data. Try
it, run `make`, and see which checks fail. (Real hardware wouldn't behave like
that; the simulation and the synthesized circuit would disagree. That's why
`@(*)` exists.)

Next: **26-decoder**, one-hot outputs and avoiding latches.

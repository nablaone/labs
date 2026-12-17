# 27-priority-encoder: which request wins

**Goal:** make all 256 checks pass by filling in the `always @(*)` block in
`prio_enc.v`, then solve it a second way.

## The idea

Exercise 26 went from a number to one-hot lines. This goes back: from request
lines to the number of the one that wins. Several lines may be 1 at once, so
there's a **priority**: the highest-numbered one wins.

```
req:    7 6 5 4 3 2 1 0
        0 0 1 0 0 1 1 0      -> valid = 1, idx = 5
```

This is an interrupt controller in miniature. Eight devices raise requests,
the CPU must serve one, and the most urgent wins. The 6502 does the same with
NMI over IRQ, and every bus arbiter is a priority encoder at heart (lesson 15's
arbiter gave the video priority over the CPU).

## What you write

```verilog
    always @(*) begin
        // ---- TODO: your code starts here ----
        idx   = 3'd0;
        valid = 1'b0;
        // ---- your code ends here ----
    end
```

Keep the two default lines first (no latch, exercise 26), then add the logic.

## Two ways

**A `for` loop.** In an `always @(*)` block, a loop doesn't run over time. The
tool **unrolls** it into one copy of the body per value of `i`, all wired up
at once. Statements later in the block override earlier ones, so a loop that
goes **up** from bit 0 to bit 7 and assigns whenever `req[i]` is 1 leaves the
**highest** set bit as the final value. In hardware that's a chain of eight
2:1 muxes, each later one able to override the ones before.

```verilog
for (i = 0; i < 8; i = i + 1)
    if (...) begin ... end
```

`i` is an `integer` (32 bits); `i[2:0]` gives its low 3 bits for `idx`.

**`casez`.** A `case` in which `?` in a pattern means "don't care". The first
matching branch wins:

```verilog
casez (req)
    8'b1???????: ...        // bit 7 set, the rest doesn't matter
    8'b01??????: ...
    ...
    default: ...
endcase
```

That's the priority written as a table, one row per winner.

## Run it

```
make            # FAIL now (got x: the block reads no input yet), PASS when you're done
make lint
```

<details>
<summary>Hint: the loop</summary>

Inside the loop: if `req[i]` is 1, set `idx` to `i[2:0]` and `valid` to 1.
Going up from 0, the last one to do that is the highest.
</details>

## Then

Solve it the other way too (`casez` if you used the loop, or the reverse).
Both pass, and both are the same circuit to the synthesis tool. With
`casez`, `make lint` warns that `i` is "not driven, nor used": the loop
variable is declared but nothing uses it any more. Delete the `integer i;`
line and lint is quiet. Lint isn't only about bugs; it flags leftovers too.

Then make the loop go **down** from 7 to 0 without changing its body, and run
the test. Which bit wins now? What would you have to add to make the downward
loop correct?

Next: **28-full-adder**, adding with gates.

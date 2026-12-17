# 33-dff: the first memory

**Goal:** make all 200 checks pass with one line in `dff.v`.

## The idea

Everything so far was combinational: outputs follow inputs, nothing is
remembered. A **D flip-flop** remembers one bit. At each rising edge of the
clock it **samples** `d` and holds that value on `q` until the next edge.
Between edges, `d` can do anything; `q` doesn't care.

In signal terms it's a **sample-and-hold** clocked at the clock rate, or a
one-sample delay: `q` is `d` delayed to the next clock tick, the `z⁻¹` of a
digital filter. Every register, counter, state machine and pipeline is built
from these.

```
          +-----+
    d --->|D   Q|---> q
          |     |
  clk --->|>    |
          +-----+
```

## Syntax you need

```verilog
always @(posedge clk) begin      // run at every rising edge of clk, and only then
    q <= d;                      // <= : non-blocking assignment
end
```

- `@(posedge clk)` is the difference from `always @(*)`: this block doesn't
  react to `d` changing, only to the clock's rising edge. That's what makes
  it a flip-flop rather than a gate.
- Inside clocked blocks, assign with **`<=`** (non-blocking). It means "at
  this edge, q will become d", and every `<=` in the design takes effect
  together, the way all the flip-flops on a chip switch on the same edge.
  Exercise 39 shows what goes wrong with `=` here.

## What you write

```verilog
    always @(posedge clk) begin
        // ---- TODO: your code starts here ----
        q <= 1'b0;
        // ---- your code ends here ----
    end
```

## Run it

```
make            # FAIL now, PASS when you're done
make wave       # clk, d, q: q steps only at rising edges
```

The test checks `q` twice per cycle: just after the edge, and later after `d`
has changed twice more. A flip-flop passes both.

## Then

Break it in two instructive ways, run `make` after each, and look at the
waveform:

1. Change `always @(posedge clk)` to `always @(*)`. Now `q` follows `d` at
   once: a wire, not memory. The "late in the cycle" checks fail.
2. Change it to `always @(clk or d)` with `if (clk) q <= d;` inside. That's a
   **latch**: transparent while the clock is high, holding while it's low.
   Some checks fail: the ones where `d` changes while the clock is high.

Next: **34-dff-reset-enable**, starting from a known value, and holding on purpose.

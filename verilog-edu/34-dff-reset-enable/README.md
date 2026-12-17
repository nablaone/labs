# 34-dff-reset-enable: a known start, and holding on purpose

**Goal:** make all 600 checks pass with an `if` / `else if` inside the
clocked block in `dffre.v`.

## The idea

A plain flip-flop has two problems in a real design:

- **At power-up its value is unknown** (in simulation: `x`). A CPU's program
  counter or a state machine's state must start somewhere definite. A
  **reset** input forces the flip-flop to 0.
- **It loads on every edge.** Often a register should keep its value for many
  cycles and load only when told to. An **enable** input decides, edge by
  edge: load `d`, or hold.

Priorities: reset wins over enable, and enable decides between load and hold.

| rst | en | at the rising edge, q becomes |
|---|---|---|
| 1 | x | 0 |
| 0 | 1 | d |
| 0 | 0 | q (holds) |

The enable is really a **mux in front of the flip-flop**: it chooses between
`d` and the flip-flop's own output, fed back. Holding is "loading what you
already have". Exercise 23's mux, now in a loop through a register.

```
              +-----+    +-----+
   d -------->|1    |    |     |
              | MUX |--->|D   Q|---+---> q
         +--->|0    |    |     |   |
         |    +--^--+    |>    |   |
         |       en      +-----+   |
         +-------------------------+
```

**Synchronous** reset means the reset acts only at a clock edge, like
everything else in the block. (An *asynchronous* reset acts immediately, at
any time: `always @(posedge clk or posedge rst)`. Both exist. This course's
lessons use synchronous resets, and so does this test: it pulses `rst` between
edges and expects nothing to happen.)

## What you write

```verilog
    always @(posedge clk) begin
        // ---- TODO: your code starts here ----
        q <= 1'b0;
        // ---- your code ends here ----
    end
```

## Syntax you need

```verilog
if (a)          x <= ...;
else if (b)     x <= ...;
                                // no final else: x keeps its value
```

In a **clocked** block, a path that doesn't assign `q` is fine and means
"hold". That's exactly the flip-flop's memory, not an accident. (Compare
exercise 26: in an `always @(*)` block the same missing branch made an
unwanted latch. In a clocked block, memory is what you asked for.)

## Run it

```
make            # FAIL now, PASS when you're done
make wave
```

<details>
<summary>Hint</summary>

Reset first: `if (rst) q <= 0; else if (en) q <= d;`. Nothing else is needed.
</details>

## Then

Swap the order, checking `en` first and `rst` second, and run the test. Which
cycles fail, and why? Then try the asynchronous version, `always @(posedge
clk or posedge rst)`, and see which checks it fails here.

Next: **35-register**, 16 of these side by side, written by bytes.

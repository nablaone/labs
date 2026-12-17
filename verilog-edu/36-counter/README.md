# 36-counter: a register that feeds itself

**Goal:** make all 4,798 checks pass. Two counters are built from your code,
one counting to 10 and one to 256, and both must count, hold, reset and wrap
correctly.

## The idea

A counter is a register whose input is **its own output plus one**:

```
          +--------+     +----------+
     +--->|  + 1   |---->| register |---+---> count
     |    +--------+     +----------+   |
     +----------------------------------+
```

A loop through an adder and a register: the register holds the state, the
adder computes the next state from it. Every clock edge, one step around the
loop. In DSP terms it's an **accumulator** with a constant input of 1, and
like an NCO's phase accumulator it wraps around.

Here it wraps at `MAX`, not only at 256: after `MAX-1` comes 0. A modulo-10
counter counts decimal digits.

**wrap** is the counter's carry out: 1 while the counter sits at `MAX-1` *and*
is about to step (en is 1). It is **combinational**, an `assign` from the
counter's own state and `en`, so it's ready *before* the edge that wraps.
That's what makes counters chainable: feed `wrap` of the ones-digit counter
into the `en` of a tens-digit counter, and the tens digit steps exactly when
the ones digit goes from 9 to 0.

## What you write

```verilog
    // ---- TODO: your code starts here ----
    always @(posedge clk) begin
        count <= 8'd0;
    end
    assign wrap = 1'b0;
    // ---- your code ends here ----
```

Inside the always block: reset, then on enable either wrap to 0 or add 1.
Replace the `assign wrap` line.

## Syntax you need

```verilog
count <= count + 8'd1;            // next state from the current one
MAX - 1                           // a parameter is a constant: usable in expressions
count == MAX - 1                  // 1 bit: true or false
```

## Run it

```
make            # FAIL now, PASS when you're done
make wave       # dut10.count: 0..9; dut10.wrap pulses at 9
```

<details>
<summary>Hint: the wrap condition</summary>

The counter goes back to 0 at an edge where `en` is 1 and `count` is `MAX-1`,
which is the same condition as `wrap`. You can use `wrap` inside the always
block too.
</details>

<details>
<summary>Hint: MAX = 256</summary>

`MAX - 1` is 255, and `count + 1` in 8 bits is already 0 after 255, so the
256 counter wraps by itself. But writing the wrap explicitly works for both.
</details>

## Then

Chain two counters into a 00-99 counter: a new module with two `counter
#(.MAX(10))` instances, the first one's `wrap` driving the second one's `en`.
Exercise 29 showed how to wire instances.

Next: **37-edge-detector**, a pulse when a signal goes from 0 to 1.

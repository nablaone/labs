# 35-register: 16 flip-flops, written by bytes

**Goal:** make all 400 checks pass by writing the reset and two byte writes in
`reg16.v`.

## The idea

A **register** is several flip-flops side by side, sharing a clock: a whole
bus stored at once. `reg [15:0] q` with `q <= d` in a clocked block is 16
flip-flops of exercise 33, no more.

The new part is **byte enables**. A 16-bit (or 32-bit) bus usually lets the
CPU write *part* of a word: `we[0]` for the low byte, `we[1]` for the high
byte. A CPU storing one byte into a 16-bit memory word must not disturb the
other byte. Each byte of the register gets its own enable, as if it were two
8-bit registers from exercise 34 that share a reset.

```
d[15:8] ---> [ 8 flip-flops, enable we[1] ] ---> q[15:8]
d[7:0]  ---> [ 8 flip-flops, enable we[0] ] ---> q[7:0]
```

## What you write

```verilog
    always @(posedge clk) begin
        // ---- TODO: your code starts here ----
        q <= 16'd0;
        // ---- your code ends here ----
    end
```

## Syntax you need

You can assign a **slice** of a register in a clocked block. The bits you
don't assign hold:

```verilog
q[7:0]  <= d[7:0];        // only these 8 flip-flops load; q[15:8] holds
```

Two separate `if`s (not `if`/`else if`) let both bytes load in the same edge.

## Run it

```
make            # FAIL now, PASS when you're done
make wave       # we, d and q in hex: watch one byte change while the other stays
```

<details>
<summary>Hint</summary>

```
if (rst) q <= 0;
else begin
    if (we[0]) ...low byte...
    if (we[1]) ...high byte...
end
```
</details>

## Then

The same register with a parameter for the number of bytes, `parameter BYTES
= 2`, and `we` of `BYTES` bits, needs a loop: one `if` per byte. Inside a
clocked block a `for` loop unrolls just like in exercise 27, and a slice can
be indexed by the loop variable with `q[8*i +: 8]` ("8 bits starting at bit
8·i"). Try it.

Next: **36-counter**, a register that feeds itself.

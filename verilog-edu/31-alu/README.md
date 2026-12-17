# 31-alu: an arithmetic logic unit

**Goal:** make all 262,144 checks pass (every `a`, every `b`, all four
operations), with the right `y`, `carry` and `zero` each time.

## The idea

The ALU is the calculator at the heart of a CPU: two operands in, an
operation code in, a result and **flags** out. The flags say something about
the result, and the next instruction can branch on them. On the 6502, `BEQ`
branches on zero and `BCS` on carry.

```
          a    b
          |    |
        +--------+
  op -->|  ALU   |--> carry
        |        |--> zero
        +--------+
            |
            y
```

Inside it's everything from the earlier exercises put together: an adder, a
subtractor, gates, and a mux (`case` on `op`) choosing which result comes out.
In hardware all four operations are computed all the time, and the mux picks
one. Like a set of parallel signal paths and a selector at the end.

**Carry** has two meanings:
- after ADD, the **carry out**: the 9th bit of the sum. `200 + 100 = 300`
  doesn't fit in 8 bits: y = 300 - 256 = 44, carry = 1.
- after SUB, **no borrow**: carry = 1 when `a >= b`, so the subtraction didn't
  have to borrow. That's the 6502's and ARM's convention, so `CMP` followed by
  `BCS` means "branch if greater or equal".

**Zero** is 1 when all 8 bits of y are 0. Any operation can produce it.

## What you write

```verilog
    // ---- TODO: your code starts here ----
    always @(*) begin
        y     = 8'd0;
        carry = 1'b0;
    end
    assign zero = 1'b0;
    // ---- your code ends here ----
```

Keep the defaults and add a `case (op)` inside the always block; replace the
`assign zero` line.

## Syntax you need

```verilog
{carry, y} = a + b;        // a 9-bit target: the sum's 9th bit lands in carry
a - b, a >= b              // subtraction and comparison work on buses
y == 8'd0                  // a comparison is 1 bit: true or false
```

When the target on the left is 9 bits wide (`{carry, y}`), Verilog computes
`a + b` with 9 bits, so the carry isn't lost.

## Run it

```
make            # FAIL now, PASS when you're done (the test takes a few seconds)
```

The test prints at most 3 failures per operation and a count per operation,
so you can see which ones work already.

<details>
<summary>Hint: zero</summary>

It's the same for every operation, so it doesn't belong in the `case`: one
`assign` comparing `y` with 0. (Or `~|y`: "none of the bits is 1", a
reduction from exercise 24.)
</details>

<details>
<summary>Hint: SUB's carry</summary>

Either compare directly, `carry = (a >= b);`, or do what the hardware does:
`a - b` is `a + ~b + 1` (two's complement), and the carry out of *that*
addition is exactly "no borrow". `{carry, y} = a + {1'b0, ~b} + 9'd1;` gives
both at once.
</details>

## Then

Compare with lesson 09 (`09-6502-alu`), the 6502's real ALU: the same idea
with more operations, decimal mode, and two more flags. **Overflow** (V) is
the carry's equivalent for *signed* numbers: `100 + 100 = 200` fits in 8 bits
unsigned, but as signed numbers (-128..127) it overflowed into a negative
result. Adding a V output would be a good extra.

That finishes the combinational part except for 32-seven-segment. Next come
clocks and memory: **33-dff**.

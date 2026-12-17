# 28-full-adder: adding with gates

**Goal:** make all 8 checks pass with two `assign` lines using only gates,
`& | ^ ~`, no `+`.

## The idea

Adding binary numbers by hand works like decimal: column by column from the
right, with a carry into the next column. One column takes three bits (a, b,
and the carry from the column before) and gives two (the sum bit for this
column, and a carry for the next). That one column is a **full adder**:

| a | b | cin | count of 1s | cout | sum |
|---|---|---|---|---|---|
| 0 | 0 | 0 | 0 | 0 | 0 |
| 0 | 0 | 1 | 1 | 0 | 1 |
| 0 | 1 | 0 | 1 | 0 | 1 |
| 0 | 1 | 1 | 2 | 1 | 0 |
| 1 | 0 | 0 | 1 | 0 | 1 |
| 1 | 0 | 1 | 2 | 1 | 0 |
| 1 | 1 | 0 | 2 | 1 | 0 |
| 1 | 1 | 1 | 3 | 1 | 1 |

Look at the table by the count of ones:

- **sum** is 1 when the count is odd: 1 or 3. You've built an "odd number of
  ones" detector before (exercise 24's parity).
- **cout** is 1 when the count is 2 or more: **at least two** of the three
  inputs are 1. That's a majority vote.

Every adder in every CPU is built from this cell, or from faster variants of it.

## What you write

```verilog
    // ---- TODO: your code starts here ----
    assign sum  = 1'b0;
    assign cout = 1'b0;
    // ---- your code ends here ----
```

## Run it

```
make            # FAIL now, PASS when you're done
```

<details>
<summary>Hint: sum</summary>

XOR of all three inputs.
</details>

<details>
<summary>Hint: cout</summary>

"At least two are 1" = (a and b) or (a and cin) or (b and cin).
</details>

## Then

`+` is allowed in Verilog, of course: `assign {cout, sum} = a + b + cin;` is
the same circuit, written as arithmetic. The concatenation `{cout, sum}` on
the left makes a 2-bit target, so the result's carry has somewhere to go. Try
it: the test passes too. The gate version is for seeing what's inside.

Next: **29-ripple-adder**, four of these wired into a 4-bit adder.

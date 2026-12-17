# 30-generate-adder: any width, with `generate`

**Goal:** make all 4,128 checks pass by writing a `generate` loop that builds
the carry chain from N full adders. The test builds your adder at three widths
(3, 8 and 16 bits) from the same code.

## The idea

Exercise 29 wired four full adders by hand. For 8, 32 or 64 bits that's
copy-paste, and an error waiting to happen. `generate` makes the copies for
you, **before** simulation or synthesis: it's not a loop that runs, it's an
instruction to place N copies of a block, numbered 0 to N-1, each with its
own wires. It's the "×N" next to a channel strip in a schematic.

The width is a **parameter**. `N = 8` is only the default; whoever
instantiates the module can choose:

```verilog
adder_n #(.N(16)) my_adder (...);        // a 16-bit one
```

This is how one module serves every width. The test uses this to build three
adders from your code.

## Syntax you need

```verilog
genvar i;                                  // a loop variable that exists only while generating
generate
    for (i = 0; i < N; i = i + 1) begin : col        // : col names the copies col[0], col[1], ...
        full_adder fa (.a(a[i]), ...);              // inside, i is a constant: 0 in the first copy, ...
    end
endgenerate
```

- Every copy gets the same instance name (`fa`). The block name keeps them
  apart: `col[0].fa`, `col[1].fa`, ….
- Inside, `i` can index buses, and so can `i + 1`.
- (The `generate`/`endgenerate` words are optional in modern Verilog, but they
  make it clear what is going on.)

## What you write

```verilog
    // ---- TODO: your code starts here ----
    // replace this line with a generate loop of full_adder instances
    assign sum = {N{1'b0}};
    // ---- your code ends here ----
```

`c[0] = cin` and `cout = c[N]` are already connected above it.

## Run it

```
make            # FAIL now, PASS when you're done
make wave       # dut8.col[0].fa ... dut8.col[7].fa: the copies
make lint
```

<details>
<summary>Hint: one column</summary>

Column `i` adds `a[i]` and `b[i]` with carry-in `c[i]`; its sum goes to
`sum[i]`, its carry-out to `c[i+1]`.
</details>

## Then

Look at lesson 21's `gpu/gpu.v`, which uses the same pattern to build N line
engines (`core[0]`, `core[1]`, …) and N memory banks. And `make lint` checks
only the default width, so try `adder_n #(.N(1))` in your head: does the code
still make sense for a 1-bit adder? (`c` is then 2 bits: `c[0]` and `c[1]`.)

Next: **31-alu**, an adder, a subtractor and logic, chosen by an opcode.

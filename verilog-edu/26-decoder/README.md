# 26-decoder: one-hot outputs, and the latch trap

**Goal:** make all 12 checks pass, and get `make lint` to say nothing (no latch).

## The idea

A **decoder** turns a number into a **one-hot** pattern: of its 4 outputs,
exactly one is 1, the one whose number is on the input. It's the opposite of
a multiplexer's select: the mux *uses* a number to pick an input, the decoder
*produces* one select line per choice. Every memory and bus has one. The
address decoder in lesson 14 raises one slave's select, and a RAM chip
decodes its address into one row line.

```
in | en | y
---+----+------
 x |  0 | 0000
 0 |  1 | 0001
 1 |  1 | 0010
 2 |  1 | 0100
 3 |  1 | 1000
```

## The latch trap

Inside `always @(*)`, if some path through the code does **not** assign `y`,
then on that path `y` has to keep its old value. Keeping a value needs
memory, so the tool builds a **latch**: a storage element nobody asked for,
transparent while a condition holds and frozen otherwise. In a schematic it's
an output with a hidden feedback loop. It breaks timing analysis, and in
simulation the output gets stuck.

```verilog
always @(*)
    if (en) y = ...;          // and when en = 0?  y keeps its old value: a latch
```

Two ways to make sure every path assigns:
- an `else` (and a `default` in every `case`);
- or a **default assignment at the top**: `y = 4'b0000;` first, then the `if`
  and `case` override it where needed. The last assignment wins.

The second is the usual habit: it can't be forgotten in one branch.

## What you write

```verilog
    always @(*) begin
        // ---- TODO: your code starts here ----
        y = 4'b0000;
        // ---- your code ends here ----
    end
```

Keep `y = 4'b0000;` as the first line (it's the default), and add an `if (en)`
with a `case (in)` inside.

## Syntax you need

```verilog
if (condition) statement;
if (condition) begin ... end else begin ... end

case (in)
    2'd0: y = 4'b0001;
    ...
endcase
```

## Run it

Before you start, the test shows `got xx` (unknown), not `00`. An
`always @(*)` block runs when one of the signals it **reads** changes, and the
skeleton reads none: `y = ...0;` is a constant. So the block never runs, and
`y` is never assigned. Once your code reads `en` and `in`, it runs.

```
make            # FAIL now, PASS when you're done
make lint       # Verilator: warns "LATCH" if some path leaves y unassigned
```

<details>
<summary>Hint</summary>

```
y = 4'b0000;           // default
if (en)
    case (in)
        ...four lines...
    endcase
```
</details>

## Then

1. Make the latch on purpose: delete the default line `y = 4'b0000;`. Run
   `make`: the checks right after `en` drops fail, because `y` keeps its last
   value. Run `make lint` and read the warning. Put the line back.
2. The whole decoder is also one expression: `assign y = en ? (4'b0001 << in) : 4'b0000;`
   (`<<` shifts the 1 left by `in` places). Same circuit.

Next: **27-priority-encoder**, the reverse direction: from one-hot back to a number.

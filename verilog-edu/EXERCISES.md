# Exercises: writing Verilog

Lessons 01-21 are for reading: finished designs with tests. From 22 on, the
directories are **exercises** for writing: each one has a single thing to
implement, a skeleton with the structure already written, and a test suite.

## How an exercise works

```
22-gates/
  README.md     the goal, the idea, the syntax you need, hints
  gates.v       the skeleton: ports and structure are given; fill in the TODO region
  tb.v          the test suite (don't edit it)
  Makefile      make: run the tests;  make wave: the waveform;  make lint: Verilator
  .exercise     marks the directory as an exercise
```

- The skeleton compiles as it is. Outputs are tied to 0 in the TODO region,
  so `make` works from the start and shows what fails.
- You write only between `TODO: your code starts here` and `your code ends here`:
  from one line to about twenty.
- The test prints every failing case with its inputs, expected and actual
  values (the first 10), then `PASS: all N checks` or `FAIL: k of N checks wrong`.
  Combinational exercises are tested exhaustively, every input combination.
  Clocked ones run scripted scenarios against a model in the testbench.
- `make` at the top level skips exercises (unsolved skeletons fail);
  `make exercises` runs them all and lists which ones pass.

## The plan

### Part A: combinational logic (no clock)

| # | Exercise | You write | Concept |
|---|---|---|---|
| 22 | `gates` | AND, OR, XOR, NAND, NOT | `assign`, bitwise operators |
| 23 | `mux2` | a 2:1 multiplexer | the `? :` operator |
| 24 | `vectors` | upper nibble, swap nibbles, reverse bits, sign-extend, parity | buses: `[7:0]`, slicing, `{ }` concatenation, reduction |
| 25 | `mux4-case` | a 4:1 multiplexer, 8 bits wide | `always @(*)` + `case` |
| 26 | `decoder` | 2-to-4 decoder with enable | one-hot outputs, default values (no latches) |
| 27 | `priority-encoder` | the number of the highest input that is 1 | `casez` / a `for` loop in `always` |
| 28 | `full-adder` | a 1-bit adder from gates | sum and carry logic |
| 29 | `ripple-adder` | a 4-bit adder built from four `full_adder`s | component aggregation: instantiating and wiring modules |
| 30 | `generate-adder` | the same, N bits | `generate` / `genvar` |
| 31 | `alu` | ADD, SUB, AND, OR, plus zero and carry flags | combining it all |
| 32 | `seven-segment` | hex digit to segments | a lookup table as `case` |

### Part B: with a clock

| # | Exercise | You write | Concept |
|---|---|---|---|
| 33 | `dff` | one D flip-flop | `always @(posedge clk)`, `<=` |
| 34 | `dff-reset-enable` | the same with synchronous reset and enable | priority of reset over enable |
| 35 | `register` | a 16-bit register with byte enables | a flip-flop per bit; writing part of a word |
| 36 | `counter` | up counter with enable and wrap | state + next-state logic |
| 37 | `edge-detector` | a one-clock pulse on a rising edge | remembering the previous value |
| 38 | `tick-generator` | an enable pulse every N clocks | prescaler (no clock dividing) |
| 39 | `shift-register` | serial in, parallel out | a chain of flip-flops (a delay line) |
| 40 | `lfsr` | 8-bit pseudo-random sequence | feedback taps (a digital noise generator) |
| 41 | `fsm-sequence` | detect the bit pattern `1011` | a state machine: state register + next-state `case` |
| 42 | `fsm-traffic` | traffic lights with timed states | an FSM plus a counter working together |

### Part C: buses and putting components together

| # | Exercise | You write | Concept |
|---|---|---|---|
| 43 | `bus-mux` | 3 devices onto one read bus | address decoder + return mux |
| 44 | `regfile` | 4 registers, 2 read ports, 1 write | arrays, multiple ports |
| 45 | `ram` | a synchronous RAM | the block-RAM pattern, the read arrives a clock later |
| 46 | `fifo` | a FIFO using the given RAM | aggregation: RAM + two pointers + a counter |
| 47 | `handshake` | a slave answering `valid`/`ready` | a bus transfer protocol |
| 48 | `uart-tx` | a serial transmitter from the given tick generator, shift register and FSM | aggregation: connecting your own parts |

## Status

| # | State |
|---|---|
| 22-36 | written |
| 37-48 | planned |

Reference solutions aren't in the repository yet (where to keep them is
undecided). Every exercise's test was checked against one while it was written.

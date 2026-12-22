# fpga/01-uart-echo: first design on the Tang Nano 20K

The first lesson that runs on real hardware. The FPGA talks to the Mac over
the board's USB cable: the on-board debugger chip (BL616) is both the JTAG
programmer and a USB-serial adapter, wired to FPGA pins 69 (TX) and 70 (RX).

- At power-on it sends a greeting.
- Each byte you type comes back with the case of letters swapped (`Hello` ->
  `hELLO`), so you can tell the FPGA answered and not the terminal. Enter comes
  back as CR LF; `?` sends the greeting again.
- The six LEDs show the low 6 bits of the last byte received.

| File | |
|---|---|
| `uart_tx.v` | 8N1 transmitter: a 10-bit shift register (start, 8 data, stop), one bit every 234 clocks |
| `uart_rx.v` | 8N1 receiver: two-flip-flop synchronizer, finds the start bit's edge, samples each bit in its middle |
| `top.v` | power-on reset, greeting ROM (a string constant), echo logic, LEDs |
| `tb.v` | the PC: types into `uart_rx`, decodes `uart_tx`, at the real 27 MHz and 115200 baud |
| `../tangnano20k.cst` | which pin is which signal |
| `../board.mk` | synthesis, place and route, bitstream, load, terminal |

## Run it

```
brew install yosys nextpnr-himbaechel openfpgaloader minicom
uv tool install apycula      # provides gowin_pack

make            # simulate: PASS
make bit        # yosys -> nextpnr -> gowin_pack: build/top.fs
make load       # into the FPGA's SRAM (gone at power-off)
make flash      # into the board's flash (loads at every power-on)
make term       # minicom at 115200; quit with Ctrl-A, then X, then Enter
```

The board shows up as two ports: `/dev/cu.usbserial-…0` is JTAG,
`…1` is the UART. `make term` picks the second.

## Baud rate from a 27 MHz clock

Each bit lasts `27 000 000 / 115 200 = 234.375` clocks; we count 234, so our
bits are 0.16 % short. The receiver samples in the middle of each bit and
re-syncs on every start bit, so the error only has to stay under about half a
bit after 10 bits: roughly 4-5 %. The 16550 in `14-6502-soc` divides by 16 x a
whole number instead, made for a 1.8432 MHz crystal; at 27 MHz its nearest
divisor (15) would be 2.3 % off. That still works, but with a smaller margin.

## What's different from simulation

- **No reset button**: the FPGA loads every flip-flop with its initial value
  when the bitstream is loaded, so `reg [15:0] por = 0` counting up gives a
  reset at power-on. (Icarus supports the same initial values, so `tb.v`
  sees the same reset.)
- **`uart_rx` is asynchronous**: the PC's bits don't follow our clock. The first
  flip-flop to sample it can go metastable; the second one gives it a clock
  to settle. Lesson 14's UART does the same (`rx_sync`).
- **Timing**: nextpnr reports the fastest clock the routed design could run
  at (about 250 MHz here) and checks it against 27 MHz.

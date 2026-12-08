# Shared rules for every example. Each example's Makefile sets:
#   DESIGN  - the synthesizable design files (hardware)
#   TB      - the testbench file (simulation only)
#   LINT_DESIGN - optional: files to lint, if not all of DESIGN
# and then includes this file.

IVERILOG ?= iverilog
VVP      ?= vvp
VERILATOR ?= verilator
IVFLAGS  ?= -g2012 -Wall
TOP      ?= tb
LINT_DESIGN ?= $(DESIGN)

BUILD    := build
SIM      := $(BUILD)/sim
WAVE     := $(BUILD)/wave.vcd

.PHONY: all sim wave lint clean FORCE
all: sim

$(BUILD):
	@mkdir -p $@

# Compile: parse + elaborate design and testbench into a simulation program.
# Always rebuilt (FORCE): it takes a fraction of a second, and macOS's make 3.81
# compares timestamps only to the second, so an edit made within the same second
# as the last build would otherwise run a stale simulation.
$(SIM): $(DESIGN) $(TB) FORCE | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -s $(TOP) -o $@ $(DESIGN) $(TB)

FORCE:

# Simulate: run it from the example directory (so $readmemh finds its files),
# keep a log, and pass only if the testbench printed PASS.
sim: $(SIM)
	@$(VVP) -n $(SIM) | tee $(BUILD)/sim.log
	@grep -q '^PASS' $(BUILD)/sim.log

# Open the waveform (GTKWave or Surfer, whichever is installed).
wave: sim
	@if command -v surfer >/dev/null; then surfer $(WAVE); \
	 elif command -v gtkwave >/dev/null; then gtkwave $(WAVE); \
	 else echo "No waveform viewer: brew install --cask gtkwave  (or install Surfer)"; fi

# Lint the design only (not the testbench) with Verilator, if installed.
lint:
	@if command -v $(VERILATOR) >/dev/null; then $(VERILATOR) --lint-only -Wall $(LINT_DESIGN); \
	 else echo "verilator not installed: brew install verilator"; fi

clean:
	rm -rf $(BUILD)

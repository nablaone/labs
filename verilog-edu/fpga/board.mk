# Rules to put a design on the Tang Nano 20K. A lesson's Makefile sets
#   DESIGN   - the synthesizable files (as for simulation)
#   FPGA_TOP - the top module (default: top)
#   SYNTH_ARGS - more options for synth_gowin (optional)
#   SYNTH_PRE  - yosys commands to run before it, each ending in ; (optional)
# and includes ../../common.mk and then this file.
#
# Toolchain (all open source):
#   brew install yosys nextpnr-himbaechel openfpgaloader minicom
#   uv tool install apycula          # gowin_pack: routed design -> bitstream
#
#   make bit     synthesize, place and route, pack: build/top.fs
#   make load    load into the FPGA's SRAM (fast, lost at power-off)
#   make flash   write to the board's flash (kept, loads at power-on)
#   make term    serial terminal at 115200 baud (minicom: Ctrl-A then X to quit)

BOARD_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
FPGA_TOP  ?= top
CST       ?= $(BOARD_DIR)tangnano20k.cst
DEVICE    := GW2AR-LV18QN88C8/I7
FAMILY    := GW2A-18C
BAUD      ?= 115200
FREQ_MHZ  ?= 27
SYNTH_ARGS ?=
SYNTH_PRE  ?=
# The debugger's second channel is the UART (the first is JTAG).
PORT      ?= $(lastword $(sort $(wildcard /dev/cu.usbserial-*)))

SYNTH := $(BUILD)/synth.json
PNR   := $(BUILD)/pnr.json
FS    := $(BUILD)/$(FPGA_TOP).fs

.PHONY: bit load flash term

bit: $(FS)

# Synthesis: Verilog -> Gowin cells (LUT4, DFF, BSRAM, ...).
$(SYNTH): $(DESIGN) | $(BUILD)
	yosys -q -l $(BUILD)/yosys.log -p "read_verilog $(DESIGN); $(SYNTH_PRE) synth_gowin $(SYNTH_ARGS) -top $(FPGA_TOP) -json $@"

# Place and route: put the cells on the chip, connect them, check the timing.
$(PNR): $(SYNTH) $(CST)
	nextpnr-himbaechel -q -l $(BUILD)/nextpnr.log --json $< --write $@ \
	  --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=$(CST) --freq $(FREQ_MHZ)
	@grep -E 'Max frequency|Device utilisation|LUT4|DFF|IOB' $(BUILD)/nextpnr.log | tail -6

# Pack: the routed design -> the bitstream file the FPGA loads.
$(FS): $(PNR)
	gowin_pack -d $(FAMILY) -o $@ $<

load: $(FS)
	openFPGALoader -b tangnano20k $<

flash: $(FS)
	openFPGALoader -b tangnano20k -f $<

term:
	@test -n "$(PORT)" || { echo "no /dev/cu.usbserial-* port: is the board plugged in?"; exit 1; }
	minicom -D $(PORT) -b $(BAUD) -8 -o

# A 6502 computer on the Tang Nano 20K that runs FreeRTOS.
#
#   make          firmware, then the unit tests and the whole computer simulated
#   make fw       only the firmware: build/rom.hex (first run fetches FreeRTOS)
#   make unit     testbenches of the timer, UART and GPU
#   make sim      the whole computer: types commands, checks UART and screen
#   make bit      synthesize, place and route, pack: build/top.fs (about 1 minute)
#   make load     into the FPGA's SRAM (gone at power-off)
#   make flash    into the board's flash (starts at every power-on)
#   make term     serial terminal at 115200 baud (minicom: Ctrl-A then X to quit)
#   make lint, make clean, make distclean (also removes the fetched FreeRTOS)
#
# brew install cc65 icarus-verilog verilator yosys nextpnr-himbaechel openfpgaloader minicom
# uv tool install apycula          # gowin_pack

BUILD := build
.DEFAULT_GOAL := test
.PHONY: test fw unit sim bit load flash term lint clean distclean
test: unit sim

$(BUILD):
	@mkdir -p $@

# ---- FreeRTOS: cloned once at a pinned version (gitignored) -----------------------
KERNEL_URL := https://github.com/FreeRTOS/FreeRTOS-Kernel.git
KERNEL_REF := V11.3.3
K          := third_party/FreeRTOS-Kernel-$(KERNEL_REF)
$(K)/.fetched:
	@rm -rf $(K).tmp; mkdir -p third_party
	git -c advice.detachedHead=false clone --quiet --depth 1 --branch $(KERNEL_REF) $(KERNEL_URL) $(K).tmp
	@touch $(K).tmp/.fetched; rm -rf $(K); mv $(K).tmp $(K)

# ---- firmware ----------------------------------------------------------------------
CFLAGS := -t none -Or -Ifw -Iport -I$(K)/include
FW_C   := $(wildcard fw/*.c) port/port.c
KERN_C := tasks.c queue.c list.c heap_4.c
OBJS   := $(addprefix $(BUILD)/,crt0.o portasm.o $(notdir $(FW_C:.c=.o)))
KOBJS  := $(addprefix $(BUILD)/,$(KERN_C:.c=.o))
vpath %.c fw port $(K) $(K)/portable/MemMang
vpath %.s fw port

fw: $(BUILD)/rom.hex

# Warnings in the kernel's own sources are hidden; errors never are.
$(BUILD)/%.s: %.c $(K)/.fetched | $(BUILD)
	@echo "cc65  $*.c"
	@cc65 $(CFLAGS) --create-dep $(BUILD)/$*.d -o $@ $< 2> $(BUILD)/$*.err; rc=$$?; \
	 case "$<" in $(K)/*) grep -v Warning $(BUILD)/$*.err;; *) cat $(BUILD)/$*.err;; esac; exit $$rc
$(BUILD)/%.o: $(BUILD)/%.s
	@ca65 -t none -o $@ $<
$(BUILD)/crt0.o $(BUILD)/portasm.o: $(BUILD)/%.o: %.s | $(BUILD)
	@echo "ca65  $<"
	@ca65 -t none -o $@ $<
.SECONDARY: $(patsubst %.o,%.s,$(filter-out %crt0.o %portasm.o,$(OBJS)) $(KOBJS))

$(BUILD)/freertos.lib: $(KOBJS)
	@rm -f $@; ar65 a $@ $(KOBJS)
$(BUILD)/rom.bin: $(OBJS) $(BUILD)/freertos.lib fw/computer.cfg
	ld65 -C fw/computer.cfg -m $(BUILD)/fw.map -Ln $(BUILD)/fw.lbl -o $@ $(OBJS) $(BUILD)/freertos.lib none.lib
	@awk '/^(STARTUP|ONCE|CODE|RODATA|DATA) /{r=r $$1 "=" $$4 " "} /^BSS /{b=$$4} \
	  END{print "      ROM (hex): " r "of 97FA; BSS " b " of 5800"}' $(BUILD)/fw.map
$(BUILD)/rom.hex: $(BUILD)/rom.bin
	@xxd -p -c1 $< > $@
-include $(wildcard $(BUILD)/*.d)

# ---- hardware ------------------------------------------------------------------------
RTL     := $(wildcard rtl/*.v)
SOC_RTL := $(filter-out rtl/top.v rtl/clocks.v rtl/hdmi_out.v rtl/tmds_encoder.v,$(RTL))
GPU_RTL := rtl/wb_gpu.v rtl/line_engine.v rtl/char_engine.v rtl/font_rom.v rtl/vram_bank.v

lint: $(BUILD)/rom.hex
	verilator --lint-only -Wall sim/lint.vlt --timing --top-module top $(RTL) sim/gowin_cells.v

unit: | $(BUILD)
	@iverilog -g2012 -s tb -o $(BUILD)/tb_timer rtl/wb_timer.v sim/tb_timer.v
	@iverilog -g2012 -s tb -o $(BUILD)/tb_uart rtl/wb_uart16550.v sim/tb_uart.v
	@iverilog -g2012 -s tb -o $(BUILD)/tb_gpu $(GPU_RTL) sim/tb_gpu.v
	@for t in timer uart gpu; do vvp -n $(BUILD)/tb_$$t > $(BUILD)/tb_$$t.log; \
	  grep -E '^(PASS|FAIL)' $(BUILD)/tb_$$t.log; grep -q '^PASS' $(BUILD)/tb_$$t.log || exit 1; done

$(BUILD)/vsoc/Vsoc: $(SOC_RTL) sim/computer.cpp sim/lint.vlt | $(BUILD)
	@verilator --cc --exe --build -O3 --x-assign fast -CFLAGS -O2 -Wno-fatal --top-module soc --Mdir $(BUILD)/vsoc \
	  sim/lint.vlt $(SOC_RTL) ../../sim/computer.cpp > $(BUILD)/verilator.log 2>&1 || { cat $(BUILD)/verilator.log; exit 1; }
# Four parts of the test at the same time, each a computer of its own.
SIM_PARTS := shell clock load reset
sim: $(BUILD)/vsoc/Vsoc $(BUILD)/rom.hex
	@for p in $(SIM_PARTS); do $(BUILD)/vsoc/Vsoc $$p > $(BUILD)/sim_$$p.log 2>&1 & done; wait; \
	 rc=0; for p in $(SIM_PARTS); do cat $(BUILD)/sim_$$p.log; grep -q '^PASS' $(BUILD)/sim_$$p.log || rc=1; done; exit $$rc

# ---- the board --------------------------------------------------------------------------
PORT ?= $(lastword $(sort $(wildcard /dev/cu.usbserial-*)))
FS   := $(BUILD)/top.fs

# yosys 0.72 crashes re-encoding the 6502's int_kind register as a state machine
# when a core has no interrupts at all (core 1): leave that register as written.
$(BUILD)/synth.json: $(RTL) $(BUILD)/rom.hex font/font8x8.hex
	yosys -q -l $(BUILD)/yosys.log -p 'read_verilog $(RTL); setattr -set fsm_encoding "none" cpu6502/w:int_kind; synth_gowin -family gw2a -top top -json $@'
# About a quarter of all placements (4 of 15) give a computer that crashes at boot, although
# nextpnr reports no problem: the same netlist works with another seed, and a bad
# layout fails the same way at half the clock speed. The cause is not known. So
# the seed is fixed to one tested on the board. After a change to the hardware,
# test again, and if it doesn't boot: make bit SEED=12 (delete build/pnr.json first).
SEED ?= 11
$(BUILD)/pnr.json: $(BUILD)/synth.json tangnano20k.cst
	nextpnr-himbaechel -q -l $(BUILD)/nextpnr.log --json $< --write $@ --device GW2AR-LV18QN88C8/I7 \
	  --vopt family=GW2A-18C --vopt cst=tangnano20k.cst --freq 27 --seed $(SEED)
	@grep -E 'Max frequency|LUT4:|DFF:|BSRAM:' $(BUILD)/nextpnr.log | tail -5
$(FS): $(BUILD)/pnr.json
	gowin_pack -d GW2A-18C -o $@ $<
bit: $(FS)
load: $(FS)
	openFPGALoader -b tangnano20k $<
flash: $(FS)
	openFPGALoader -b tangnano20k -f $<
term:
	@test -n "$(PORT)" || { echo "no /dev/cu.usbserial-* port: is the board plugged in?"; exit 1; }
	minicom -D $(PORT) -b 115200 -8 -o

clean:
	rm -rf $(BUILD)
distclean: clean
	rm -rf third_party

# A 6502 computer on the Tang Nano 20K that runs FreeRTOS.
#
#   make          firmware, then the unit tests and the whole computer simulated
#   make fw       only the firmware: build/computer.bin (first run fetches FreeRTOS)
#   make run      send the firmware to the board over the UART and start it
#   make mctest   the multicore test on the board, for 40 seconds (then: make run)
#   make rtostest the same for FreeRTOS on both cores
#   make ramtest  the SDRAM: 60 seconds of waiting, then short rounds
#   make unit     testbenches of the timer, UART, GPU, SPI and the cache with the SDRAM
#   make sim      the whole computer: types commands, checks UART and screen
#   make bit      synthesize, place and route, pack: build/top.fs (about 1 minute)
#   make load     into the FPGA's SRAM (gone at power-off)
#   make flash    into the board's flash (starts at every power-on)
#   make sdcard DISK=disk4 [WRITE=1]   the firmware to an SD card in the Mac's reader
#   make term     serial terminal at 115200 baud (minicom: Ctrl-A then X to quit)
#   make lint, make clean, make distclean (also removes the fetched FreeRTOS)
#
# brew install cc65 icarus-verilog verilator yosys nextpnr-himbaechel openfpgaloader minicom
# uv tool install apycula          # gowin_pack

BUILD := build
.DEFAULT_GOAL := test
.PHONY: test fw run mctest rtostest ramtest unit sim bit load flash sdcard term lint clean distclean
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
CFLAGS := -t none -Or -Ifw -Iport -Isd -I$(K)/include
FW_C   := $(wildcard fw/*.c) port/port.c
KERN_C := tasks.c queue.c list.c heap_4.c
OBJS   := $(addprefix $(BUILD)/,crt0.o time.o portasm.o smp.o sd.o $(notdir $(FW_C:.c=.o)))
KOBJS  := $(addprefix $(BUILD)/,$(KERN_C:.c=.o))
vpath %.c fw port test $(K) $(K)/portable/MemMang
vpath %.s fw port test sd

fw: $(BUILD)/computer.bin

# Warnings in the kernel's own sources are hidden; errors never are.
$(BUILD)/%.s: %.c $(K)/.fetched | $(BUILD)
	@echo "cc65  $*.c"
	@cc65 $(CFLAGS) --create-dep $(BUILD)/$*.d -o $@ $< 2> $(BUILD)/$*.err; rc=$$?; \
	 case "$<" in $(K)/*) grep -v Warning $(BUILD)/$*.err;; *) cat $(BUILD)/$*.err;; esac; exit $$rc
$(BUILD)/%.o: $(BUILD)/%.s
	@ca65 -t none -o $@ $<
$(addprefix $(BUILD)/,crt0.o time.o portasm.o smp.o sd.o mc_asm.o): $(BUILD)/%.o: %.s | $(BUILD)
	@echo "ca65  $<"
	@ca65 -t none -D WITH_WRITE -o $@ $<
.SECONDARY: $(BUILD)/mc.s $(BUILD)/rtos.s $(patsubst %.o,%.s,$(filter-out %crt0.o %time.o %portasm.o %smp.o %sd.o,$(OBJS)) $(KOBJS))

$(BUILD)/freertos.lib: $(KOBJS)
	@rm -f $@; ar65 a $@ $(KOBJS)
$(BUILD)/linked.bin: $(OBJS) $(BUILD)/freertos.lib fw/computer.cfg
	ld65 -C fw/computer.cfg -m $(BUILD)/fw.map -Ln $(BUILD)/fw.lbl -o $@ $(OBJS) $(BUILD)/freertos.lib none.lib
$(BUILD)/computer.bin: $(BUILD)/linked.bin tools/image.py
	@python3 tools/image.py $< $@
	@awk '/^BSS /{print "      variables to $$" $$3 " of $$E9FF"}' $(BUILD)/fw.map
run: $(BUILD)/computer.bin
	@test -n "$(PORT)" || { echo "no /dev/cu.usbserial-* port: is the board plugged in?"; exit 1; }
	@python3 tools/load.py $(PORT) $<

# ---- the multicore test: another program for the boot ROM ----------------------------
$(BUILD)/mctest.linked: $(BUILD)/crt0.o $(BUILD)/mc.o $(BUILD)/mc_asm.o $(BUILD)/smp.o fw/computer.cfg
	ld65 -C fw/computer.cfg -m $(BUILD)/mctest.map -o $@ $(filter %.o,$^) none.lib
$(BUILD)/mctest.bin: $(BUILD)/mctest.linked tools/image.py
	@python3 tools/image.py $< $@
mctest: $(BUILD)/mctest.bin
	@test -n "$(PORT)" || { echo "no /dev/cu.usbserial-* port: is the board plugged in?"; exit 1; }
	@python3 tools/load.py $(PORT) $< --watch 40

# ---- the FreeRTOS test: the firmware with other tasks ----------------------------------
$(BUILD)/rtostest.linked: $(BUILD)/rtos.o $(filter-out %main.o %shell.o %clock.o,$(OBJS)) $(BUILD)/freertos.lib fw/computer.cfg
	ld65 -C fw/computer.cfg -m $(BUILD)/rtostest.map -o $@ $(filter %.o,$^) $(BUILD)/freertos.lib none.lib
$(BUILD)/rtostest.bin: $(BUILD)/rtostest.linked tools/image.py
	@python3 tools/image.py $< $@
rtostest: $(BUILD)/rtostest.bin
	@test -n "$(PORT)" || { echo "no /dev/cu.usbserial-* port: is the board plugged in?"; exit 1; }
	@python3 tools/load.py $(PORT) $< --watch 40

$(BUILD)/ramtest.bin: test/ram.s fw/computer.cfg tools/image.py | $(BUILD)
	@ca65 -t none -o $(BUILD)/ram.o test/ram.s
	@ld65 -C fw/computer.cfg -o $(BUILD)/ram_linked.bin $(BUILD)/ram.o none.lib
	@python3 tools/image.py $(BUILD)/ram_linked.bin $@
ramtest: $(BUILD)/ramtest.bin
	@python3 tools/load.py $(PORT) $< --watch 75

# ---- the boot ROM: part of the hardware, in the bitstream ---------------------------
$(BUILD)/boot.hex: boot/boot.s boot/boot.cfg sd/sd.s | $(BUILD)
	ca65 -o $(BUILD)/boot.o boot/boot.s
	ca65 -o $(BUILD)/boot_sd.o sd/sd.s
	ld65 -C boot/boot.cfg -m $(BUILD)/boot.map -o $(BUILD)/boot.bin $(BUILD)/boot.o $(BUILD)/boot_sd.o
	@awk '/^CODE /{printf "      boot ROM: %d of 2042 bytes\n", ("0x" $$4) + 0}' $(BUILD)/boot.map
	@xxd -p -c1 $(BUILD)/boot.bin > $@
-include $(wildcard $(BUILD)/*.d)

# ---- hardware ------------------------------------------------------------------------
RTL     := $(wildcard rtl/*.v)
SOC_RTL := $(filter-out rtl/top.v rtl/clocks.v rtl/hdmi_out.v rtl/tmds_encoder.v,$(RTL))
GPU_RTL := rtl/wb_gpu.v rtl/line_engine.v rtl/char_engine.v rtl/font_rom.v

lint: $(BUILD)/boot.hex
	verilator --lint-only -Wall sim/lint.vlt --timing --top-module top $(RTL) sim/gowin_cells.v

unit: | $(BUILD)
	@iverilog -g2012 -s tb -o $(BUILD)/tb_timer rtl/wb_timer.v sim/tb_timer.v
	@iverilog -g2012 -s tb -o $(BUILD)/tb_uart rtl/wb_uart16550.v sim/tb_uart.v
	@iverilog -g2012 -s tb -o $(BUILD)/tb_gpu $(GPU_RTL) sim/tb_gpu.v
	@iverilog -g2012 -s tb -o $(BUILD)/tb_spi rtl/wb_spi.v sim/tb_spi.v
	@iverilog -g2012 -s tb -o $(BUILD)/tb_cache rtl/wb_cache.v rtl/sdram_ports.v rtl/sdram.v sim/tb_cache.v
	@for t in timer uart gpu spi cache; do vvp -n $(BUILD)/tb_$$t > $(BUILD)/tb_$$t.log; \
	  grep -E '^(PASS|FAIL)' $(BUILD)/tb_$$t.log; grep -q '^PASS' $(BUILD)/tb_$$t.log || exit 1; done

$(BUILD)/vsoc/Vsoc: $(SOC_RTL) sim/computer.cpp sim/lint.vlt | $(BUILD)
	@verilator --cc --exe --build -O3 --x-assign fast -CFLAGS -O2 -Wno-fatal --top-module soc --Mdir $(BUILD)/vsoc \
	  sim/lint.vlt $(SOC_RTL) ../../sim/computer.cpp > $(BUILD)/verilator.log 2>&1 || { cat $(BUILD)/verilator.log; exit 1; }
# Eight parts of the test at the same time, each a computer of its own.
SIM_PARTS := shell clock load reset boot mctest rtostest card
sim: $(BUILD)/vsoc/Vsoc $(BUILD)/boot.hex $(BUILD)/computer.bin $(BUILD)/mctest.bin $(BUILD)/rtostest.bin
	@for p in $(SIM_PARTS); do $(BUILD)/vsoc/Vsoc $$p > $(BUILD)/sim_$$p.log 2>&1 & done; wait; \
	 rc=0; for p in $(SIM_PARTS); do cat $(BUILD)/sim_$$p.log; grep -q '^PASS' $(BUILD)/sim_$$p.log || rc=1; done; exit $$rc

# ---- the board --------------------------------------------------------------------------
PORT ?= $(lastword $(sort $(wildcard /dev/cu.usbserial-*)))
FS   := $(BUILD)/top.fs

# yosys 0.72 crashes re-encoding the 6502's int_kind register as a state machine
# when a core has no interrupts at all (core 1): leave that register as written.
$(BUILD)/synth.json: $(RTL) $(BUILD)/boot.hex font/font8x8.hex
	yosys -q -l $(BUILD)/yosys.log -p 'read_verilog $(RTL); setattr -set fsm_encoding "none" cpu6502/w:int_kind; synth_gowin -family gw2a -top top -json $@'
# In an earlier version 4 of 15 placements gave a computer that crashes at boot, although
# nextpnr reports no problem: the same netlist works with another seed, and a bad
# layout fails the same way at half the clock speed. The cause is not known. So
# the seed is fixed to one tested on the board. After a change to the hardware,
# test again, and if it doesn't boot: make bit SEED=14 (delete build/pnr.json first).
SEED ?= 15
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
sdcard: $(BUILD)/computer.bin
	@test -n "$(DISK)" || { echo "which disk? See: diskutil list external physical"; exit 1; }
	sudo python3 tools/sdcard.py $(DISK) $< $(if $(WRITE),--write)
term:
	@test -n "$(PORT)" || { echo "no /dev/cu.usbserial-* port: is the board plugged in?"; exit 1; }
	minicom -D $(PORT) -b 115200 -8 -o

clean:
	rm -rf $(BUILD)
distclean: clean
	rm -rf third_party

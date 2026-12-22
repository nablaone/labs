# Two 6502 cores and a GPU on Wishbone, with HDMI, on the Tang Nano 20K.
# The CPUs, arbiter, RAM, UART and system control are 17's, the line engine is
# 21's and the ROM is 02's, all used as they are.
DUAL   := ../../17-6502-dual
GPU21  := ../../21-6502-gpu/gpu
DESIGN := top.v soc_gpu.v bus/wb_intercon.v \
          gpu/wb_gpu.v gpu/char_engine.v gpu/font_rom.v gpu/vram_bank.v $(GPU21)/line_engine.v \
          hdmi/clocks.v hdmi/hdmi_out.v hdmi/tmds_encoder.v ../02-6502-soc/wb_rom.v \
          $(DUAL)/cpu/cpu6502_wb.v $(DUAL)/cpu/cpu6502.v $(DUAL)/cpu/alu6502.v \
          $(DUAL)/cpu/regs6502.v $(DUAL)/cpu/pc6502.v $(DUAL)/bus/wb_arbiter.v \
          $(DUAL)/ram/wb_ram.v $(DUAL)/sysctl/wb_sysctl.v $(DUAL)/uart/wb_uart16550.v
TB     := tb.v sim/gowin_cells.v          # the PLL and the I/O serializers, for simulation
LINT_DESIGN = sim/lint.vlt --top-module top $(DESIGN) sim/gowin_cells.v

# CLKDIV and OSER10 with this chip's options; the 126 MHz clock drives only those.
SYNTH_ARGS := -family gw2a
# yosys 0.72 crashes re-encoding the 6502's int_kind register as a state machine
# when a core has no interrupts at all (core 1): leave that register as written.
SYNTH_PRE  := setattr -set fsm_encoding \"none\" cpu6502/w:int_kind;
include ../../common.mk
include ../board.mk

# The testbench's second run: S1 pressed. `make -j2 sim s1` does both at once.
.PHONY: s1
s1: firmware/rom.hex | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -s $(TOP) -o $(BUILD)/sim_s1 $(DESIGN) $(TB)
	@$(VVP) -n $(BUILD)/sim_s1 +s1 | tee $(BUILD)/s1.log
	@grep -q '^PASS' $(BUILD)/s1.log

# Waveforms only for `make wave`: they make the simulation slower.
wave: SIM_ARGS := +wave

# firmware/rom.hex is committed too, so simulation and synthesis work without cc65.
sim $(SYNTH): firmware/rom.hex font/font8x8.hex
firmware/rom.hex: firmware/firmware.s firmware/soc.cfg | $(BUILD)
	@if command -v ca65 >/dev/null; then \
	  ca65 firmware/firmware.s -o $(BUILD)/firmware.o -l $(BUILD)/firmware.lst && \
	  ld65 -C firmware/soc.cfg $(BUILD)/firmware.o -o $(BUILD)/rom.bin -m $(BUILD)/firmware.map && \
	  xxd -p -c1 $(BUILD)/rom.bin > $@ && echo "firmware: $@"; \
	else echo "ca65 not installed: using the committed $@"; fi

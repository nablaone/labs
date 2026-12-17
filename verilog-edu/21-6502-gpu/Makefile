# The AHB/APB 6502 SoC with a GPU: hardware line drawing, several cores, its own VRAM.
DESIGN := soc.v cpu/cpu6502_ahb.v cpu/cpu6502.v cpu/alu6502.v cpu/regs6502.v cpu/pc6502.v \
          bus/ahb_decoder.v bus/ahb2apb.v ram/ahb_ram.v cache/ahb_cache.v \
          flash/ahb_spiflash.v uart/apb_uart16550.v \
          gpu/gpu.v gpu/line_engine.v gpu/vram_bank.v
TB     := tb.v flash/spiflash_model.v     # the flash chip is on the board, not in the SoC
include ../common.mk

# Firmware: assembled with cc65 (brew install cc65) into the 16 KB flash image.
# firmware/flash.hex is committed too, so the simulation runs without cc65.
sim: firmware/flash.hex
firmware/flash.hex: firmware/firmware.s firmware/soc.cfg | $(BUILD)
	@if command -v ca65 >/dev/null; then \
	  ca65 firmware/firmware.s -o $(BUILD)/firmware.o -l $(BUILD)/firmware.lst && \
	  ld65 -C firmware/soc.cfg $(BUILD)/firmware.o -o $(BUILD)/flash.bin -m $(BUILD)/firmware.map && \
	  xxd -p -c1 $(BUILD)/flash.bin > $@ && echo "firmware: $@"; \
	else echo "ca65 not installed: using the committed $@"; fi

# The same picture with one drawing core, and with four cores on one memory port.
one:
	@$(MAKE) --no-print-directory sim IVFLAGS="$(IVFLAGS) -Ptb.ENGINES=1"
oneport:
	@$(MAKE) --no-print-directory sim IVFLAGS="$(IVFLAGS) -Ptb.BANKS=1"
.PHONY: one oneport

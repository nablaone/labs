# A dual-core 6502 SoC: two cores and a video DMA on one Wishbone bus.
DESIGN := soc.v cpu/cpu6502_wb.v cpu/cpu6502.v cpu/alu6502.v cpu/regs6502.v cpu/pc6502.v \
          bus/wb_arbiter.v bus/wb_intercon.v ram/wb_ram.v video/wb_video.v cache/wb_cache.v sysctl/wb_sysctl.v \
          flash/wb_spiflash.v uart/wb_uart16550.v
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

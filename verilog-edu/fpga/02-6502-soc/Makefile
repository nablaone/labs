# 14's 6502 SoC on the Tang Nano 20K. The CPU, bus, RAM, framebuffer and UART
# are used from 14-6502-soc as they are; this lesson adds the ROM, the SoC
# wiring around it and the board top level.
SOC    := ../../14-6502-soc
DESIGN := top.v soc_fpga.v wb_rom.v \
          $(SOC)/cpu/cpu6502_wb.v $(SOC)/cpu/cpu6502.v $(SOC)/cpu/alu6502.v \
          $(SOC)/cpu/regs6502.v $(SOC)/cpu/pc6502.v $(SOC)/bus/wb_intercon.v \
          $(SOC)/ram/wb_ram.v $(SOC)/framebuffer/wb_framebuffer.v $(SOC)/uart/wb_uart16550.v
TB     := tb.v
include ../../common.mk
include ../board.mk

# Firmware: a copy of 14's firmware.s and soc.cfg, with the UART divisor for
# 27 MHz (15: 27 000 000 / (16 * 15) = 112 500 baud). firmware/rom.hex is
# committed too, so simulation and synthesis work without cc65.
sim $(SYNTH): firmware/rom.hex
firmware/rom.hex: firmware/firmware.s firmware/soc.cfg | $(BUILD)
	@if command -v ca65 >/dev/null; then \
	  ca65 firmware/firmware.s -o $(BUILD)/firmware.o -l $(BUILD)/firmware.lst && \
	  ld65 -C firmware/soc.cfg $(BUILD)/firmware.o -o $(BUILD)/rom.bin -m $(BUILD)/firmware.map && \
	  xxd -p -c1 $(BUILD)/rom.bin > $@ && echo "firmware: $@"; \
	else echo "ca65 not installed: using the committed $@"; fi

# make term stays at 115200: 2.3 % off 112500, which 8N1 tolerates (tested on
# the board, both directions), and a rate every terminal program offers.

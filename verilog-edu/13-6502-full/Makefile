# A complete 6502. The ALU (with decimal mode added), registers and PC started
# in lessons 09-11; copied here so the lesson stands alone.
DESIGN := cpu6502.v alu6502.v regs6502.v pc6502.v
TB     := tb.v
include ../common.mk

# Klaus Dormann's 6502 functional test: downloaded, not committed (GPLv3).
DORMANN_URL := https://raw.githubusercontent.com/Klaus2m5/6502_65C02_functional_tests/master/bin_files/6502_functional_test.bin

$(BUILD)/6502_functional_test.bin: | $(BUILD)
	curl -fsSL -o $@ $(DORMANN_URL)

$(BUILD)/dormann.hex: $(BUILD)/6502_functional_test.bin
	xxd -p -c1 $< > $@

# 96 million clocks: Icarus needs over 15 minutes, Verilator (compiled to C++)
# about half a minute.
.PHONY: dormann
dormann: $(BUILD)/dormann.hex
	$(VERILATOR) --binary -j 0 --timing -Wno-fatal -Wno-lint -Wno-style --top-module tb \
	    -Mdir $(BUILD)/vl -o vtb $(DESIGN) tb_dormann.v >/dev/null
	@$(BUILD)/vl/vtb | tee $(BUILD)/dormann.log
	@grep -q '^PASS' $(BUILD)/dormann.log

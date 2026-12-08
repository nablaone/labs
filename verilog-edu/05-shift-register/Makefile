DESIGN := shift_nb.v shift_bl.v
TB     := tb.v
# Lint only the correct design; shift_bl.v is wrong on purpose (see lint-wrong).
LINT_DESIGN := shift_nb.v
include ../common.mk

# Show Verilator catching the blocking-assignment bug. Expected to fail.
.PHONY: lint-wrong
lint-wrong:
	-$(VERILATOR) --lint-only -Wall shift_bl.v

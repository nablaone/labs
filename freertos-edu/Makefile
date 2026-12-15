# freertos-edu: FreeRTOS on 32-bit RISC-V, running on QEMU's 'virt' machine.
# One directory per lesson; shared code in common/, shared rules in common.mk.
#
#   make             fetch FreeRTOS (first time only) and build every lesson
#   make test        run every lesson in QEMU, print a summary
#   make 03-queue    run one lesson interactively (quit: Ctrl-A then X)
#   make check       check that the host tools are installed
#   make clean       remove every lesson's build/
#   make distclean   also remove the fetched dependencies

.DEFAULT_GOAL := all
include deps.mk

LESSONS := $(sort $(patsubst %/,%,$(wildcard [0-9][0-9]-*/)))

.PHONY: all test check clean distclean $(LESSONS)

all: deps
	@for d in $(LESSONS); do $(MAKE) --no-print-directory -C $$d elf || exit 1; done

test: all
	@pass=0; fail=0; \
	for d in $(LESSONS); do \
	  printf '\n=== %s ===\n' $$d; \
	  if $(MAKE) --no-print-directory -C $$d test; then pass=$$((pass+1)); else fail=$$((fail+1)); fi; \
	done; \
	printf '\n%d passed, %d failed\n' $$pass $$fail; test $$fail -eq 0

$(LESSONS): deps
	@$(MAKE) --no-print-directory -C $@ run

check:
	@ok=1; \
	for t in git "$(CC)" "$(LD)" $(QEMU); do \
	  if command -v $$t >/dev/null 2>&1; then echo "ok       $$t"; else echo "MISSING  $$t"; ok=0; fi; \
	done; \
	if "$(CC)" --print-targets 2>/dev/null | grep -q riscv32; then echo "ok       clang has the riscv32 target"; \
	else echo "MISSING  riscv32 target in $(CC)"; ok=0; fi; \
	if [ $$ok = 0 ]; then echo; echo "Install with: brew install llvm lld qemu"; exit 1; fi

clean:
	@for d in $(LESSONS); do $(MAKE) --no-print-directory -C $$d clean; done

distclean: clean
	rm -rf $(DEPS_DIR)

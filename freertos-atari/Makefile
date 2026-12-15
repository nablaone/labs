# freertos-atari: FreeRTOS on the Atari 800 (6502), built with cc65, run in atari800.
# One directory per lesson; the port in port/, shared code in common/.
#
#   make             fetch FreeRTOS (first time only) and build every lesson
#   make test        run every lesson headless, print a summary
#   make 02-tasks    run one lesson in an emulator window
#   make check       check that the host tools are installed
#   make clean       remove every lesson's build/
#   make distclean   also remove the fetched dependencies

.DEFAULT_GOAL := all
include deps.mk

LESSONS := $(sort $(patsubst %/,%,$(wildcard [0-9][0-9]-*/)))

.PHONY: all test check clean distclean $(LESSONS)

all: deps
	@for d in $(LESSONS); do $(MAKE) --no-print-directory -C $$d xex || exit 1; done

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
	for t in git $(CC65) $(CA65) $(CL65) $(AR65) $(ATARI800); do \
	  if command -v $$t >/dev/null 2>&1; then echo "ok       $$t"; else echo "MISSING  $$t"; ok=0; fi; \
	done; \
	if [ $$ok = 0 ]; then echo; echo "Install with: brew install cc65 atari800"; exit 1; fi

clean:
	@for d in $(LESSONS); do $(MAKE) --no-print-directory -C $$d clean; done

distclean: clean
	rm -rf $(DEPS_DIR)

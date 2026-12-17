# Run every example: make        (or: make clean, make lint)
# Exercises (directories with a .exercise file) are skeletons until solved, so
# they're left out here; make exercises runs them and lists which ones pass.
ALL       := $(sort $(patsubst %/,%,$(wildcard [0-9][0-9]-*/)))
EXERCISES := $(sort $(patsubst %/.exercise,%,$(wildcard [0-9][0-9]-*/.exercise)))
EXAMPLES  := $(filter-out $(EXERCISES),$(ALL))

.PHONY: all sim lint clean exercises $(ALL)
all sim:
	@pass=0; fail=0; \
	for d in $(EXAMPLES); do \
	  printf '\n=== %s ===\n' $$d; \
	  if $(MAKE) --no-print-directory -C $$d sim; then pass=$$((pass+1)); else fail=$$((fail+1)); echo "*** $$d FAILED"; fi; \
	done; \
	printf '\n%d passed, %d failed\n' $$pass $$fail; test $$fail -eq 0

lint:
	@fail=0; \
	for d in $(EXAMPLES); do \
	  printf '=== %s: ' $$d; \
	  if out=$$($(MAKE) --no-print-directory -C $$d lint 2>&1); then echo ok; else echo FAILED; echo "$$out"; fail=$$((fail+1)); fi; \
	done; \
	test $$fail -eq 0

exercises:
	@pass=0; \
	for d in $(EXERCISES); do \
	  if $(MAKE) --no-print-directory -C $$d sim >/dev/null 2>&1; then echo "  done  $$d"; pass=$$((pass+1)); \
	  else echo "  todo  $$d"; fi; \
	done; \
	printf '\n%d of %d exercises pass\n' $$pass $(words $(EXERCISES))

clean:
	@for d in $(ALL); do $(MAKE) --no-print-directory -C $$d $@; done

$(ALL):
	@$(MAKE) --no-print-directory -C $@ sim

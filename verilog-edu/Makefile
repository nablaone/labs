# Run every example: make        (or: make clean, make lint)
EXAMPLES := $(sort $(patsubst %/,%,$(wildcard [0-9][0-9]-*/)))

.PHONY: all sim lint clean $(EXAMPLES)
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

clean:
	@for d in $(EXAMPLES); do $(MAKE) --no-print-directory -C $$d $@; done

$(EXAMPLES):
	@$(MAKE) --no-print-directory -C $@ sim

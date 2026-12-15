# Shared rules for every lesson. A lesson's Makefile may set
#   SRCS     - its C files (default: main.c)
#   TIMEOUT  - seconds before `make test` gives up (default: 30)
# and then includes this file. A local FreeRTOSConfig.h replaces common/'s.
#
#   make         fetch FreeRTOS (first time only), then build build/<lesson>.xex
#   make run     build and run in atari800 (a window; quit: F9 or close it)
#   make test    run headless and fast; pass if the program wrote PASS to H1:RESULT.TXT
#   make clean   remove build/

.DEFAULT_GOAL := all
include $(dir $(lastword $(MAKEFILE_LIST)))deps.mk

LESSON  := $(notdir $(CURDIR))
SRCS    ?= main.c
TIMEOUT ?= 30

BUILD   := build
HDIR    := $(CURDIR)/$(BUILD)/h
XEX     := $(BUILD)/$(LESSON).xex

K       := $(FREERTOS_KERNEL_DIR)
# -Oirs: optimize, inline runtime calls, register variables, static locals off.
CFLAGS  := -t atari -Oirs -I. -I$(COMMON) -I$(PORT) -I$(K)/include
AFLAGS  := -t atari

C_SRCS  := $(SRCS) $(COMMON)/board.c $(PORT)/port.c \
           $(K)/tasks.c $(K)/queue.c $(K)/list.c $(K)/portable/MemMang/heap_4.c
S_SRCS  := $(PORT)/portasm.s
OBJS    := $(addprefix $(BUILD)/,$(notdir $(C_SRCS:.c=.o) $(S_SRCS:.s=.o)))
vpath %.c . $(COMMON) $(PORT) $(K) $(K)/portable/MemMang
vpath %.s $(PORT)

.PHONY: all xex run test clean
.SECONDARY:

all: deps
	@$(MAKE) --no-print-directory xex

xex: $(XEX)

$(BUILD):
	@mkdir -p $@

# cc65 compiles C to assembly, ca65 assembles it. (cl65 -c ignores -o and
# would drop objects next to the sources, inside third_party/.)
# Warnings in the kernel's own sources are hidden; errors never are.
$(BUILD)/%.s: %.c | $(BUILD)
	@echo "cc65  $(notdir $<)"
	@$(CC65) $(CFLAGS) --create-dep $(BUILD)/$*.d -o $@ $< 2> $(BUILD)/$*.err; rc=$$?; \
	 $(if $(findstring $(K)/,$<),grep -v Warning $(BUILD)/$*.err,cat $(BUILD)/$*.err); exit $$rc

$(BUILD)/%.o: $(BUILD)/%.s
	@$(CA65) $(AFLAGS) -o $@ $<

$(BUILD)/%.o: %.s | $(BUILD)
	@echo "ca65  $<"
	@$(CA65) $(AFLAGS) -o $@ $<

$(XEX): $(OBJS)
	$(CL65) -t atari -m $(BUILD)/$(LESSON).map -o $@ $(OBJS)
	@ls -l $@ | awk '{print "      " $$5 " bytes"}'

run: all
	@mkdir -p $(HDIR)
	$(ATARI800) $(A8FLAGS) -run $(XEX)

# Headless (SDL dummy drivers) and as fast as the host allows (-turbo): the
# 10 Hz tick is counted in emulated time, so a 3 s lesson takes well under 1 s.
# atari800 never exits by itself: poll for RESULT.TXT, then kill it.
# Atari text ends lines with $9B (ATASCII EOL), not valid UTF-8: convert in the C locale.
ATASCII := LC_ALL=C tr '\233' '\n'

test: all
	@exec 2>/dev/null; mkdir -p $(HDIR); rm -f $(HDIR)/LOG.TXT $(HDIR)/RESULT.TXT; \
	 SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy $(ATARI800) $(A8FLAGS) -turbo -nosound -run $(XEX) \
	   > $(BUILD)/emu.log 2>&1 & pid=$$!; \
	 n=0; while [ ! -s $(HDIR)/RESULT.TXT ] && [ $$n -lt $$(( $(TIMEOUT) * 4 )) ]; do sleep 0.25; n=$$((n+1)); done; \
	 kill -9 $$pid; wait $$pid; \
	 [ -f $(HDIR)/LOG.TXT ] && $(ATASCII) < $(HDIR)/LOG.TXT; echo; \
	 result=$$($(ATASCII) < $(HDIR)/RESULT.TXT); \
	 if [ "$$result" = PASS ]; then echo "PASS $(LESSON)"; \
	 elif [ -f $(HDIR)/RESULT.TXT ]; then echo "FAIL $(LESSON)"; exit 1; \
	 else echo "FAIL $(LESSON): no result after $(TIMEOUT) s"; exit 1; fi

clean:
	rm -rf $(BUILD)

-include $(wildcard $(BUILD)/*.d)

# Shared rules for every lesson. A lesson's Makefile may set
#   SRCS     - its C files (default: main.c)
#   TIMEOUT  - seconds before `make test` gives up (default: 30)
# and then includes this file. Optional files in a lesson directory:
#   lesson_config.h  extra/changed FreeRTOS settings (see common/FreeRTOSConfig.h)
#   test.in          typed into the program by `make test` (as H1:INPUT.TXT)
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
# -Or: optimize for size, with register variables. (-Oirs, which also inlines
# runtime calls, is faster but about 4 KB bigger: lesson 04 would not fit.)
CFLAGS  := -t atari -Or -I. -I$(COMMON) -I$(PORT) -I$(K)/include \
           $(if $(wildcard lesson_config.h),-DLESSON_CONFIG)
AFLAGS  := -t atari

C_SRCS  := $(SRCS) $(COMMON)/board.c $(PORT)/port.c
S_SRCS  := $(PORT)/portasm.s
OBJS    := $(addprefix $(BUILD)/,$(notdir $(C_SRCS:.c=.o) $(S_SRCS:.s=.o)))

# The kernel goes into a library: ld65 takes from a library only the modules
# something refers to, so a lesson without queues doesn't carry queue.c (5 KB).
KERNEL_SRCS := $(K)/tasks.c $(K)/queue.c $(K)/list.c $(K)/portable/MemMang/heap_4.c
KERNEL_OBJS := $(addprefix $(BUILD)/,$(notdir $(KERNEL_SRCS:.c=.o)))
KERNEL_LIB  := $(BUILD)/freertos.lib
vpath %.c . $(COMMON) $(PORT) $(K) $(K)/portable/MemMang
vpath %.s $(PORT)

.PHONY: all xex run test clean
# Keep the compiler's assembly output (build/*.s): worth reading. Only those:
# an empty .SECONDARY: would mark every target, and make doesn't rebuild what
# depends on a missing secondary file (such as a new freertos.lib).
.SECONDARY: $(addprefix $(BUILD)/,$(notdir $(C_SRCS:.c=.s) $(KERNEL_SRCS:.c=.s)))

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

$(KERNEL_LIB): $(KERNEL_OBJS)
	@rm -f $@
	$(AR65) a $@ $(KERNEL_OBJS)

$(XEX): $(OBJS) $(KERNEL_LIB)
	$(CL65) -t atari -m $(BUILD)/$(LESSON).map -o $@ $(OBJS) $(KERNEL_LIB)
	@ls -l $@ | awk '{print "      " $$5 " bytes"}'

run: all
	@mkdir -p $(HDIR); rm -f $(HDIR)/INPUT.TXT
	$(ATARI800) $(A8FLAGS) $(A8_RUNFLAGS) -run $(XEX)

# Headless (SDL dummy drivers) and as fast as the host allows (-turbo): the
# 10 Hz tick is counted in emulated time, so a 3 s lesson takes well under 1 s.
# atari800 never exits by itself: poll for RESULT.TXT, then kill it.
# Atari text ends lines with $9B (ATASCII EOL), not valid UTF-8: convert in the C locale.
ATASCII := LC_ALL=C tr '\233' '\n'

test: all
	@exec 2>/dev/null; mkdir -p $(HDIR); rm -f $(HDIR)/LOG.TXT $(HDIR)/RESULT.TXT $(HDIR)/INPUT.TXT; \
	 if [ -f test.in ]; then LC_ALL=C tr '\n' '\233' < test.in > $(HDIR)/INPUT.TXT; fi; \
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

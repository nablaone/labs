# Shared rules for every lesson. A lesson's Makefile may set
#   SRCS     - its C files (default: main.c)
#   TEST_IN  - text typed into the UART by `make test` (default: test.in, if present)
#   TIMEOUT  - seconds before `make test` gives up (default: 20)
# and then includes this file.
#
# A lesson may also have its own FreeRTOSConfig.h: -I. comes before
# -I common, so a local copy replaces common/FreeRTOSConfig.h for that lesson.
#
#   make         fetch dependencies (first time only), then build build/<lesson>.elf
#   make run     build and run in QEMU  (quit: Ctrl-A then X)
#   make test    run without a terminal; pass if the program exits QEMU with status 0
#   make clean   remove build/

.DEFAULT_GOAL := all     # the fetch rules in deps.mk would otherwise be the default
include $(dir $(lastword $(MAKEFILE_LIST)))deps.mk

LESSON  := $(notdir $(CURDIR))
SRCS    ?= main.c
TEST_IN ?= $(wildcard test.in)
TIMEOUT ?= 20

K      := $(FREERTOS_KERNEL_DIR)
P      := $(K)/portable/GCC/RISC-V
ARCH   := --target=riscv32-unknown-elf -march=rv32imac_zicsr -mabi=ilp32 -mcmodel=medany
CFLAGS := $(ARCH) -ffreestanding -fno-builtin -nostdlib -O2 -g -Wall -MMD -MP \
          -I. -I$(COMMON) -I$(COMMON)/libc \
          -I$(K)/include -I$(P) -I$(P)/chip_specific_extensions/RISCV_MTIME_CLINT_no_extensions

KERNEL_SRCS := $(K)/tasks.c $(K)/queue.c $(K)/list.c $(K)/timers.c $(K)/stream_buffer.c \
               $(K)/portable/MemMang/heap_4.c $(P)/port.c
C_SRCS := $(SRCS) $(COMMON)/board.c $(KERNEL_SRCS)
S_SRCS := $(COMMON)/start.S $(P)/portASM.S

BUILD  := build
ELF    := $(BUILD)/$(LESSON).elf
OBJS   := $(addprefix $(BUILD)/,$(notdir $(C_SRCS:.c=.o) $(S_SRCS:.S=.o)))
vpath %.c . $(COMMON) $(K) $(K)/portable/MemMang $(P)
vpath %.S $(COMMON) $(P)

.PHONY: all elf run test clean

# Fetch first, then build in a fresh make: make caches directory listings at
# start-up, so sources that were only just downloaded must be seen by a new run.
all: deps
	@$(MAKE) --no-print-directory elf

elf: $(ELF)

$(BUILD):
	@mkdir -p $@

$(BUILD)/%.o: %.c | $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD)/%.o: %.S | $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@

$(ELF): $(OBJS) $(COMMON)/link.ld
	$(LD) -T $(COMMON)/link.ld --gc-sections $(OBJS) -o $@

run: all
	$(QEMU) $(QEMU_FLAGS) -kernel $(ELF)

# QEMU's exit status is the code the program wrote to the test device
# (qemu_exit() in common/board.c). The input is typed 1 s after start (like a
# person would; the UART driver clears its FIFO when it starts). A watchdog
# kills QEMU with SIGKILL if the program hangs: QEMU exits with status 0 on
# SIGTERM, which would look like a pass.
TEST_FEED := $(if $(TEST_IN),{ sleep 1; cat $(TEST_IN); },cat /dev/null)

test: all
	@exec 2>/dev/null; $(TEST_FEED) | $(QEMU) $(QEMU_FLAGS) -kernel $(ELF) > $(BUILD)/test.log 2>&1 & pid=$$!; \
	 { sleep $(TIMEOUT); kill -9 $$pid; } >/dev/null 2>&1 & dog=$$!; \
	 wait $$pid; rc=$$?; kill $$dog; wait $$dog; \
	 cat $(BUILD)/test.log; echo; \
	 if [ $$rc = 0 ]; then echo "PASS $(LESSON)"; \
	 else echo "FAIL $(LESSON): QEMU exit status $$rc (137 = killed after $(TIMEOUT) s)"; exit 1; fi

clean:
	rm -rf $(BUILD)

-include $(wildcard $(BUILD)/*.d)

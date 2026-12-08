# freertos-edu: FreeRTOS on 32-bit RISC-V, running on QEMU's 'virt' machine.
#
#   make             fetch dependencies (first time only), then build build/rtos.elf
#   make run         build and run in QEMU  (quit: type 'exit', or Ctrl-A then X)
#   make deps        fetch dependencies only
#   make check       check that the host tools are installed
#   make clean       remove build output
#   make distclean   also remove the fetched dependencies

.DEFAULT_GOAL := all     # the fetch rules below would otherwise be the default

# ---------------------------------------------------------------------------
# Dependencies: cloned into third_party/ at a pinned version (gitignored).
# Each one lives in a directory named after its version, so changing a *_REF
# below fetches the new version next to the old one; `make distclean` removes all.
# To add a package: define NAME_URL / NAME_REF / NAME_DIR and add $(NAME_DIR)
# to DEP_DIRS, plus one $(eval $(call fetch,...)) line.
# ---------------------------------------------------------------------------
DEPS_DIR := third_party

FREERTOS_KERNEL_URL := https://github.com/FreeRTOS/FreeRTOS-Kernel.git
FREERTOS_KERNEL_REF := V11.3.3
FREERTOS_KERNEL_DIR := $(DEPS_DIR)/FreeRTOS-Kernel-$(FREERTOS_KERNEL_REF)

DEP_DIRS := $(FREERTOS_KERNEL_DIR)

# $(call fetch,url,dir,ref): shallow-clone one tag/branch into a temporary
# directory and rename it only when complete, so an interrupted download never
# looks like a finished one.
define fetch
$(2)/.fetched:
	@echo "Fetching $(1) @ $(3)"
	@rm -rf $(2).tmp
	@mkdir -p $(DEPS_DIR)
	git -c advice.detachedHead=false clone --quiet --depth 1 --branch $(3) $(1) $(2).tmp
	@touch $(2).tmp/.fetched
	@rm -rf $(2)
	@mv $(2).tmp $(2)
endef
$(eval $(call fetch,$(FREERTOS_KERNEL_URL),$(FREERTOS_KERNEL_DIR),$(FREERTOS_KERNEL_REF)))

# ---------------------------------------------------------------------------
# Tools (Homebrew): brew install llvm lld qemu
# ---------------------------------------------------------------------------
LLVM   ?= /opt/homebrew/opt/llvm/bin
CC     := $(LLVM)/clang
LD     := /opt/homebrew/opt/lld/bin/ld.lld
QEMU   ?= qemu-system-riscv32

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
K      := $(FREERTOS_KERNEL_DIR)
P      := $(K)/portable/GCC/RISC-V
ARCH   := --target=riscv32-unknown-elf -march=rv32imac_zicsr -mabi=ilp32 -mcmodel=medany
CFLAGS := $(ARCH) -ffreestanding -fno-builtin -nostdlib -O2 -g -Wall -MMD -MP \
          -I. -Ilibc -I$(K)/include -I$(P) -I$(P)/chip_specific_extensions/RISCV_MTIME_CLINT_no_extensions

SRCS   := main.c \
          $(K)/tasks.c $(K)/queue.c $(K)/list.c $(K)/timers.c $(K)/stream_buffer.c \
          $(K)/portable/MemMang/heap_4.c $(P)/port.c
ASRCS  := start.S $(P)/portASM.S

BUILD  := build
ELF    := $(BUILD)/rtos.elf
OBJS   := $(addprefix $(BUILD)/,$(notdir $(SRCS:.c=.o) $(ASRCS:.S=.o)))
vpath %.c . $(K) $(K)/portable/MemMang $(P)
vpath %.S . $(P)

.PHONY: all deps elf run check clean distclean

# Fetch first, then build in a fresh make: make caches directory listings at
# start-up, so sources that were only just downloaded must be seen by a new run.
all: deps
	@$(MAKE) --no-print-directory elf

deps: $(addsuffix /.fetched,$(DEP_DIRS))

elf: $(ELF)

$(BUILD):
	@mkdir -p $@

$(BUILD)/%.o: %.c FreeRTOSConfig.h | $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD)/%.o: %.S | $(BUILD)
	$(CC) $(CFLAGS) -c $< -o $@

$(ELF): $(OBJS) link.ld
	$(LD) -T link.ld --gc-sections $(OBJS) -o $@

run: all
	$(QEMU) -machine virt -cpu rv32 -smp 1 -m 128M -nographic -bios none -kernel $(ELF)

check:
	@ok=1; \
	for t in git "$(CC)" "$(LD)" $(QEMU); do \
	  if command -v $$t >/dev/null 2>&1; then echo "ok       $$t"; else echo "MISSING  $$t"; ok=0; fi; \
	done; \
	if "$(CC)" --print-targets 2>/dev/null | grep -q riscv32; then echo "ok       clang has the riscv32 target"; \
	else echo "MISSING  riscv32 target in $(CC)"; ok=0; fi; \
	if [ $$ok = 0 ]; then echo; echo "Install with: brew install llvm lld qemu"; exit 1; fi

clean:
	rm -rf $(BUILD)

distclean: clean
	rm -rf $(DEPS_DIR)

-include $(wildcard $(BUILD)/*.d)

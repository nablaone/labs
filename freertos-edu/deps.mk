# Shared by the top-level Makefile and every lesson (through common.mk):
# where the fetched packages live, how they are fetched, and the host tools.

ROOT     := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
COMMON   := $(ROOT)/common

# ---------------------------------------------------------------------------
# Dependencies: cloned once into third_party/ at a pinned version (gitignored)
# and shared by all lessons. Each lives in a directory named after its version,
# so changing a *_REF fetches the new version next to the old one.
# To add a package: define NAME_URL / NAME_REF / NAME_DIR, add $(NAME_DIR) to
# DEP_DIRS, plus one $(eval $(call fetch,...)) line.
# ---------------------------------------------------------------------------
DEPS_DIR := $(ROOT)/third_party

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

.PHONY: deps
deps: $(addsuffix /.fetched,$(DEP_DIRS))

# ---------------------------------------------------------------------------
# Tools (Homebrew): brew install llvm lld qemu
# ---------------------------------------------------------------------------
LLVM   ?= /opt/homebrew/opt/llvm/bin
CC     := $(LLVM)/clang
LD     := /opt/homebrew/opt/lld/bin/ld.lld
QEMU   ?= qemu-system-riscv32
QEMU_FLAGS := -machine virt -cpu rv32 -smp 1 -m 128M -nographic -bios none

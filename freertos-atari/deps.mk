# Shared by the top-level Makefile and every lesson (through common.mk):
# where the fetched packages live, how they are fetched, and the host tools.

ROOT     := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
COMMON   := $(ROOT)/common
PORT     := $(ROOT)/port

# FreeRTOS is cloned once into third_party/ at a pinned version (gitignored).
DEPS_DIR := $(ROOT)/third_party

FREERTOS_KERNEL_URL := https://github.com/FreeRTOS/FreeRTOS-Kernel.git
FREERTOS_KERNEL_REF := V11.3.3
FREERTOS_KERNEL_DIR := $(DEPS_DIR)/FreeRTOS-Kernel-$(FREERTOS_KERNEL_REF)

DEP_DIRS := $(FREERTOS_KERNEL_DIR)

# $(call fetch,url,dir,ref): shallow-clone into a temporary directory and
# rename it only when complete.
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

# Tools (Homebrew): brew install cc65 atari800
CC65     ?= cc65
CA65     ?= ca65
CL65     ?= cl65
AR65     ?= ar65
ATARI800 ?= atari800
# Which machine and OS the emulator runs: make test OS=osb
#   altirra    Atari 800,   the emulator's built-in AltirraOS (default, no ROM files)
#   altirraxl  Atari 800XL, built-in AltirraOS
#   osb        Atari 800,   the original OS-B   } ROM dumps you provide in roms/
#   xl         Atari 800XL, the original XL OS  } (ATARIOSB.ROM, ATARIXL.ROM; gitignored)
# (An XL ROM loaded with -xl-rev custom doesn't boot in atari800 7.3.1; -xl-rev 2 does.)
OS     ?= altirra
ROMDIR ?= $(ROOT)/roms
A8_OS_altirra   := -atari -800-rev altirra
A8_OS_altirraxl := -xl -xl-rev altirra
A8_OS_osb       := -atari -800-rev custom -osb_rom $(ROMDIR)/ATARIOSB.ROM
A8_OS_xl        := -xl -xl-rev 2 -xlxe_rom $(ROMDIR)/ATARIXL.ROM
ifeq ($(A8_OS_$(OS)),)
  $(error Unknown OS=$(OS): use altirra, altirraxl, osb or xl)
endif

# PAL, BASIC off, H1: = this lesson's build/h directory. A private config file
# keeps ~/.atari800.cfg untouched.
A8FLAGS   = -config $(BUILD)/atari800-$(OS).cfg -no-autosave-config \
            $(A8_OS_$(OS)) -pal -nobasic -H1 $(HDIR) -hreadwrite

# Only for `make run` (a window):
#   - no keyboard joysticks: atari800 otherwise takes W A S D + left Ctrl
#     (joystick 1) and the numeric keypad (joystick 0) away from the Atari keyboard;
#   - a window SCALE times the Atari's 336x240 picture: make 04-shell SCALE=4
SCALE        ?= 3
A8_RUNFLAGS   = -no-kbdjoy0 -no-kbdjoy1 \
                -win-width $(shell echo $$((336 * $(SCALE)))) -win-height $(shell echo $$((240 * $(SCALE))))

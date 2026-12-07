# Build rules, run inside the riscv-lab container (IN_DOCKER=1).
# Included by the top Makefile; paths are relative to riscv/.

CROSS  := riscv64-unknown-elf-
BUILD  := build
RT     := common/sw/rt
SOC    := common/sim/soc.v
EXPS   := $(sort $(patsubst exp/%/,%,$(wildcard exp/*/)))

# ---- program build -------------------------------------------------------
# $(call prog_rules,<srcdir>,<outdir>,<march>)
# Builds <outdir>/prog.elf and <outdir>/prog.hex from all .c/.S in <srcdir>
# plus the common runtime. The hex is padded to the full RAM size
# (RAM_KB: 64 unless the experiment sets EXP_RAM_KB).
RAM_KB ?= 64
define prog_rules
$(2)/prog.elf: $(wildcard $(1)/*.c $(1)/*.S $(1)/*.h) $(wildcard $(RT)/*) $(LLM_DEPS)
	@mkdir -p $(2)
	$(CROSS)gcc -march=$(3) -mabi=ilp32 -Os -g -ffreestanding -nostdlib -Wall \
		-I$(RT) -Icommon/sw -T $(RT)/link.ld -Wl,--defsym=__ram_size=$$$$(($(RAM_KB)*1024)) $(RT)/crt0.S $(wildcard $(1)/*.c $(1)/*.S) \
		-Wl,--no-warn-rwx-segments -lgcc -o $$@
	$(CROSS)objdump -d $$@ > $(2)/prog.lst

$(2)/prog.hex: $(2)/prog.elf
	$(CROSS)objcopy -O binary --pad-to $$$$((0x80000000 + $(RAM_KB)*1024)) $$< $(2)/prog.bin
	od -An -v -tx4 -w4 $(2)/prog.bin | tr -d ' ' > $$@
endef

# Headers and generated model data are included, not compiled directly,
# so list them as dependencies: a new export (or LLM_STEPS) must rebuild.
LLM_DEPS = $(wildcard common/sw/llm/*.c common/sw/llm/*.h common/sw/llm/gen/*)

# Where a program's sources live: experiment's own sw/ wins over common/sw/.
prog_src = $(firstword $(wildcard $(EXP)/sw/$(1) common/sw/$(1)))

# ---- experiment selection ------------------------------------------------
# (skipped for `new`, where E names an experiment that doesn't exist yet)
ifneq ($(E)$(filter new,$(MAKECMDGOALS)),$(E)new)
ifneq ($(E),)
EXP := $(firstword $(wildcard exp/$(E)*))
ifeq ($(EXP),)
$(error no experiment matching exp/$(E)*; try make list)
endif
EXP_MARCH := rv32i
EXP_DEFS  :=
EXP_QEMU_CPU :=
EXP_BENCH := $(SOC)
EXP_RAM_KB := 64
EXP_SIM := icarus
EXP_SIMARGS :=
EXP_TAG :=
include $(EXP)/exp.mk
RAM_KB := $(EXP_RAM_KB)
# SIM=icarus|verilator on the command line overrides the experiment's EXP_SIM
SIM ?= $(EXP_SIM)
EXPN   := $(notdir $(EXP))
# EXP_TAG: suffix for RTL build variants of one experiment (exp 12's LANES)
EOUT   := $(BUILD)/$(EXPN)$(EXP_TAG)
PROGS  := $(if $(P),$(P),$(EXP_PROGS))
ifneq ($(filter chat,$(MAKECMDGOALS)),)
PROGS  := llm_chat
endif
TBVVP  := $(EOUT)/tb.vvp

$(foreach p,$(PROGS),$(if $(call prog_src,$(p)),,$(error program $(p) not found in $(EXP)/sw or common/sw)))
$(foreach p,$(PROGS),$(eval $(call prog_rules,$(call prog_src,$(p)),$(EOUT)/$(p),$(EXP_MARCH))))

SIM_SRCS := $(addprefix $(EXP)/,$(EXP_RTL) $(EXP_TB)) $(EXP_BENCH)

# Icarus: interpreted, slow (~50-100K cycles/s), the reference simulator
$(TBVVP): $(SIM_SRCS)
	@mkdir -p $(EOUT)
	iverilog -g2012 $(EXP_DEFS) -DRAM_KB=$(RAM_KB) -I$(EXP)/rtl -s tb -o $@ $^

# Verilator: compiled to C++, ~50-100x faster; needed for the LLM runs.
# Same testbench and bench (--timing handles the # delays).
TBVL := $(EOUT)/vl/Vtb
$(TBVL): $(SIM_SRCS)
	@mkdir -p $(EOUT)/vl
	verilator --binary --timing -O3 --timescale 1ns/1ps -Wno-fatal -Wno-lint -Wno-style \
		$(EXP_DEFS) -DRAM_KB=$(RAM_KB) -I$(EXP)/rtl --top-module tb \
		--Mdir $(EOUT)/vl -j 4 $^ > $(EOUT)/vl/build.log

ifeq ($(SIM),verilator)
SIM_BIN := $(TBVL)
SIM_CMD := ../vl/Vtb
else
SIM_BIN := $(TBVVP)
SIM_CMD := vvp -n ../tb.vvp
endif

run: $(SIM_BIN) $(foreach p,$(PROGS),$(EOUT)/$(p)/prog.hex)
	@for p in $(PROGS); do \
		echo "== $(EXPN) / $$p"; \
		(cd $(EOUT)/$$p && $(SIM_CMD) +hex=prog.hex $(EXP_SIMARGS) $(SIMARGS)) \
			| grep -v '^VCD info\|\$$finish called\|Verilog \$$finish'; \
	done

# instruction-level hotspot report: make prof E=09 P=llm
prof: $(SIM_BIN) $(foreach p,$(PROGS),$(EOUT)/$(p)/prog.hex)
	@for p in $(PROGS); do \
		echo "== $(EXPN) / $$p (profiling)"; \
		(cd $(EOUT)/$$p && $(SIM_CMD) +hex=prog.hex +prof $(EXP_SIMARGS) $(SIMARGS)) | grep '^\[' ; \
		python3 -I common/tools/profile.py $(EOUT)/$$p/prof.txt $(EOUT)/$$p/prog.elf > $(EOUT)/$$p/profile.txt; \
		cat $(EOUT)/$$p/profile.txt; \
	done

# interactive LLM on the RTL: the simulator's stdin/stdout is the UART
chat: $(SIM_BIN) $(EOUT)/llm_chat/prog.hex
	cd $(EOUT)/llm_chat && $(SIM_CMD) +hex=prog.hex +maxcycles=2000000000

lint:
	verilator --lint-only -Wall -Wno-fatal -Wno-DECLFILENAME $(EXP_DEFS) \
		$(addprefix $(EXP)/,$(EXP_RTL))
else
run lint:
	$(error give an experiment, e.g. make $@ E=01)

# no experiment: the host build of the chat (instant)
chat: $(BUILD)/llm/llm_chat_host
	@$<

$(BUILD)/llm/llm_chat_host: common/sw/llm_chat/chat.c $(wildcard common/sw/llm/*.c common/sw/llm/*.h common/sw/llm/gen/*)
	@mkdir -p $(BUILD)/llm
	gcc -O2 -Wall -Icommon/sw -o $@ $<
endif
endif

# ---- QEMU reference ------------------------------------------------------
# make qemu P=prog          common program, plain rv32i, default QEMU CPU
# make qemu E=NN P=prog     the experiment's build of prog (its -march), on
#                           the QEMU CPU named by EXP_QEMU_CPU (e.g. with RVV)
ifneq ($(P),)
ifeq ($(E),)
QELF := $(BUILD)/qemu/$(P)/prog.elf
$(eval $(call prog_rules,common/sw/$(P),$(BUILD)/qemu/$(P),rv32i))
else
QELF := $(EOUT)/$(P)/prog.elf
endif
QCPU := $(if $(EXP_QEMU_CPU),$(EXP_QEMU_CPU),rv32)
# interactive programs get no time limit
QEMU_TIMEOUT := $(if $(filter llm_chat,$(P)),0,10)
qemu: $(QELF)
	timeout $(QEMU_TIMEOUT) qemu-system-riscv32 -machine virt -bios none -nographic -cpu $(QCPU) -kernel $<
else
qemu:
	$(error give a program, e.g. make qemu P=hello)
endif

# ---- across experiments --------------------------------------------------
list:
	@for e in $(EXPS); do \
		printf '%s  %s\n' "$$e" "$$(head -1 exp/$$e/README.md | sed 's/^# [^:]*: *//')"; \
	done

# One line per experiment x program, e.g.
#   01-femto-quark hello PASS 1177 cycles
compare:
	@for e in $(EXPS); do \
		n=$${e%%-*}; \
		$(MAKE) -s run E=$$n 2>&1 | awk -v e=$$e ' \
			/^== / { p=$$4 } \
			/^\[tb\] PASS/ { print e, p, "PASS", $$4, "cycles" } \
			/^\[tb\] ABORT/ { print e, p, "ABORT", $$7, "cycles" } \
			/^\[tb\] (FAIL|TIMEOUT|ILLEGAL)/ { print e, p, $$0 }'; \
	done

all: compare

# ---- LLM model (common/sw/llm) --------------------------------------------
# make llm-gen [LLM_STEPS=32]: fetch stories260K, export int8 + tables to
# common/sw/llm/gen/, build the integer runtime for the host, measure its
# accuracy against the float reference (numpy, == llama2.c run.c), and
# write gen/expect.h, the bit-exact golden for target runs.
LLM       := common/sw/llm
LLM_GEN   := $(LLM)/gen
LLM_B     := $(BUILD)/llm
LLM_STEPS ?= 32
LLM_HF    := https://huggingface.co/karpathy/tinyllamas/resolve/main/stories260K

models/stories260K.bin models/tok512.bin:
	@mkdir -p models
	curl -sfL -o $@ $(LLM_HF)/$(notdir $@)

llm-gen: models/stories260K.bin models/tok512.bin
	@mkdir -p $(LLM_GEN) $(LLM_B)
	python3 -I $(LLM)/tools/export.py export models/stories260K.bin models/tok512.bin $(LLM_GEN)
	gcc -O2 -Wall -o $(LLM_B)/llm_host $(LLM)/llm.c $(LLM)/model_data.c $(LLM)/host/host_main.c
	gcc -O2 -Wall -DLLM_FAST_SHR -o $(LLM_B)/llm_host_sw $(LLM)/llm.c $(LLM)/model_data.c $(LLM)/host/host_main.c
	gcc -O2 -Wall -DLLM_FAST_SHR -DLLM_XOPS -I$(RT) -o $(LLM_B)/llm_host_x $(LLM)/llm.c $(LLM)/model_data.c $(LLM)/host/host_main.c
	gcc -O2 -Wall -DLLM_FAST_SHR -DLLM_XOPS -DLLM_ACCEL -I$(RT) -o $(LLM_B)/llm_host_a $(LLM)/llm.c $(LLM)/model_data.c $(LLM)/host/host_main.c
	gcc -O2 -Wall -DLLM_FAST_SHR -DLLM_XOPS -DLLM_W4 -I$(RT) -o $(LLM_B)/llm_host_w4 $(LLM)/llm.c $(LLM)/model_data.c $(LLM_GEN)/model_w4.c $(LLM)/host/host_main.c
	gcc -O2 -Wall -DLLM_FAST_SHR -DLLM_XOPS -DLLM_W4A4 -I$(RT) -o $(LLM_B)/llm_host_w4a4 $(LLM)/llm.c $(LLM)/model_data.c $(LLM_GEN)/model_w4.c $(LLM)/host/host_main.c
	python3 -I $(LLM)/tools/export.py ref models/stories260K.bin models/tok512.bin 200 $(LLM_B)/ref.tokens > $(LLM_B)/ref.txt
	$(LLM_B)/llm_host gen 200 $(LLM_B)/int.tokens > $(LLM_B)/int.txt
	$(LLM_B)/llm_host forced $(LLM_B)/ref.tokens $(LLM_B)/forced.argmax
	@echo "== float reference (200 positions)"; cat $(LLM_B)/ref.txt
	@echo "== integer runtime, host build (200 positions)"; cat $(LLM_B)/int.txt
	python3 -I $(LLM)/tools/export.py compare $(LLM_B)/ref.tokens $(LLM_B)/int.tokens $(LLM_B)/forced.argmax models/tok512.bin
	@for t in "Once upon a time" "The dog" "Tom and Lily went to the park. They saw" "x y z 123 !?"; do \
		py=$$(python3 -I $(LLM)/tools/export.py encode models/tok512.bin 512 "$$t"); \
		c=$$($(LLM_B)/llm_host encode "$$t"); \
		if [ "$$py" = "$$c" ]; then echo "encoder ok: \"$$t\" -> $$c"; \
		else echo "ENCODER MISMATCH \"$$t\": python $$py, C $$c"; exit 1; fi; \
	done
	$(LLM_B)/llm_host expect $(LLM_STEPS) $(LLM_GEN)/expect.h
	@cat $(LLM_GEN)/expect.h
	@echo "== variant LLM_FAST_SHR (must be identical to the default)"
	$(LLM_B)/llm_host_sw gen 200 $(LLM_B)/sw.tokens > /dev/null
	cmp $(LLM_B)/int.tokens $(LLM_B)/sw.tokens && echo "llm_sw: identical tokens"
	@echo "== variant LLM_XOPS (dot4 + mulsr reference semantics)"
	$(LLM_B)/llm_host_x gen 200 $(LLM_B)/x.tokens > $(LLM_B)/x.txt
	$(LLM_B)/llm_host_x forced $(LLM_B)/ref.tokens $(LLM_B)/x.forced
	@cat $(LLM_B)/x.txt
	python3 -I $(LLM)/tools/export.py compare $(LLM_B)/ref.tokens $(LLM_B)/x.tokens $(LLM_B)/x.forced models/tok512.bin
	$(LLM_B)/llm_host_x expect $(LLM_STEPS) $(LLM_GEN)/expect_x.h
	@cat $(LLM_GEN)/expect_x.h
	@echo "== variant LLM_ACCEL (matmuls on the accelerator's C model; must equal LLM_XOPS)"
	$(LLM_B)/llm_host_a gen 200 $(LLM_B)/a.tokens > /dev/null
	cmp $(LLM_B)/x.tokens $(LLM_B)/a.tokens && echo "llm_accel: identical tokens"
	@echo "== variant LLM_W4 (int4 weights x int8 activations, dot4w4l/h)"
	$(LLM_B)/llm_host_w4 gen 200 $(LLM_B)/w4.tokens > $(LLM_B)/w4.txt
	$(LLM_B)/llm_host_w4 forced $(LLM_B)/ref.tokens $(LLM_B)/w4.forced
	@cat $(LLM_B)/w4.txt
	python3 -I $(LLM)/tools/export.py compare $(LLM_B)/ref.tokens $(LLM_B)/w4.tokens $(LLM_B)/w4.forced models/tok512.bin
	$(LLM_B)/llm_host_w4 expect $(LLM_STEPS) $(LLM_GEN)/expect_w4.h
	@cat $(LLM_GEN)/expect_w4.h
	@echo "== variant LLM_W4A4 (int4 weights x int4 activations, dot8w4a4)"
	$(LLM_B)/llm_host_w4a4 gen 200 $(LLM_B)/w4a4.tokens > $(LLM_B)/w4a4.txt
	$(LLM_B)/llm_host_w4a4 forced $(LLM_B)/ref.tokens $(LLM_B)/w4a4.forced
	@cat $(LLM_B)/w4a4.txt
	python3 -I $(LLM)/tools/export.py compare $(LLM_B)/ref.tokens $(LLM_B)/w4a4.tokens $(LLM_B)/w4a4.forced models/tok512.bin
	$(LLM_B)/llm_host_w4a4 expect $(LLM_STEPS) $(LLM_GEN)/expect_w4a4.h
	@cat $(LLM_GEN)/expect_w4a4.h

.PHONY: llm-gen

# ---- scaffolding ---------------------------------------------------------
new:
	@test -n "$(E)" -a -n "$(FROM)" -a -n "$(NAME)" || \
		{ echo "usage: make new E=02 FROM=01 NAME=quark-mac"; exit 1; }
	@src=$$(ls -d exp/$(FROM)* | head -1); dst=exp/$(E)-$(NAME); \
	test -n "$$src" || { echo "no exp/$(FROM)*"; exit 1; }; \
	test ! -e $$dst || { echo "$$dst exists"; exit 1; }; \
	cp -r $$src $$dst; \
	printf '# %s: TODO one-line description\n\nDerived from: %s\n\nWhat changed:\n\nResults (make run E=%s):\n' \
		"$(E)-$(NAME)" "$$(basename $$src)" "$(E)" > $$dst/README.md; \
	sed -i "1s|.*|# Experiment $(E): derived from $$(basename $$src).|" $$dst/exp.mk; \
	echo "created $$dst from $$src"

clean:
	rm -rf $(BUILD)

.PHONY: run lint qemu list compare all new clean prof chat

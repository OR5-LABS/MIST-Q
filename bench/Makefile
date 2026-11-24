###############################################################################
# bench/Makefile — MIST-Q benchmark suite (CoreMark, Dhrystone)
###############################################################################

SHELL := /bin/bash
.DEFAULT_GOAL := all

# ---- Directories ------------------------------------------------------------
BENCH_DIR   := .
ROOT_DIR    := ..
RTL_DIR     := $(ROOT_DIR)/rtl
SHARED_RTL  := $(ROOT_DIR)/shared/three_sipp_esr/rtl
MIST_ES_RTL := $(ROOT_DIR)/shared/mist_es/rtl

BUILD_DIR   := $(BENCH_DIR)/build
V_BUILD_DIR := $(BUILD_DIR)/verilator
SIM_DIR     := $(ROOT_DIR)/sim
RESULTS_DIR := $(BENCH_DIR)/results
MISTQ_RESULTS := $(RESULTS_DIR)/mist_q
MIST_Q_RESULTS := $(MISTQ_RESULTS)

COREMARK_SRC := $(BENCH_DIR)/coremark/upstream

# ---- Toolchain detection ----------------------------------------------------
VERILATOR ?= verilator
CXX       ?= g++

ifeq ($(RISCV_GCC),)
  RISCV_GCC := $(firstword \
    $(wildcard $(RISCV_TC)/riscv-none-elf-gcc) \
    $(shell command -v riscv-none-elf-gcc      2>/dev/null) \
    $(shell command -v riscv64-unknown-elf-gcc 2>/dev/null) \
    $(shell command -v riscv64-elf-gcc         2>/dev/null) \
    $(shell command -v riscv32-unknown-elf-gcc 2>/dev/null) \
    NOTFOUND)
endif

ifneq ($(filter-out NOTFOUND,$(RISCV_GCC)),)
  GCC_PREFIX := $(patsubst %gcc,%,$(RISCV_GCC))
  OBJCOPY    := $(GCC_PREFIX)objcopy
  OBJDUMP    := $(GCC_PREFIX)objdump
  SIZE       := $(GCC_PREFIX)size
else
  $(error No RISC-V GCC found. Set RISCV_GCC= or add riscv64-unknown-elf-gcc to PATH)
endif

# ---- Compiler flags ---------------------------------------------------------
ARCH_FLAGS    := -march=rv32imac_zicsr -mabi=ilp32
COMMON_CFLAGS := $(ARCH_FLAGS) \
                 -O2 \
                 -ffreestanding \
                 -ffunction-sections \
                 -fdata-sections \
                 -fno-builtin \
                 -fno-common \
                 -Wall \
                 -nostdlib \
                 -nostartfiles

INCLUDES := -I$(BENCH_DIR)/common

LINK_SCRIPT := $(BENCH_DIR)/common/bench.ld
LDFLAGS     := -T $(LINK_SCRIPT) -Wl,--gc-sections -Wl,-Map=

# ---- Verilator Sources ------------------------------------------------------
VERILATOR_SV := \
    shared/three_sipp_esr/rtl/three_sipp_esr_pkg.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_alu.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_regfile.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_regfile_ecc.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_muldiv.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_csr.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_rvc.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_immgen.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_branch.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_decode.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_pmp.sv \
    shared/mist_es/rtl/mist_es_core.sv \
    rtl/five_sipp_af_keccak.sv \
    rtl/mist_q_keccak32.sv \
    rtl/five_sipp_af_ntt.sv \
    rtl/mist_q_ntt32.sv \
    rtl/mist_q_aes.sv \
    rtl/mist_q_sha256.sv \
    bench/verilator/bench_top.sv

VERILATOR_CPP := verilator/main.cpp

SIM_BIN := $(V_BUILD_DIR)/Vbench_top

.PHONY: verilator verilator-mist-q verilator-mist_q
verilator: $(SIM_BIN)
verilator-mist-q: $(SIM_BIN)
verilator-mist_q: $(SIM_BIN)

$(SIM_BIN): $(VERILATOR_SV:%=$(ROOT_DIR)/%) $(BENCH_DIR)/$(VERILATOR_CPP) | $(SIM_DIR)
	@echo "[VERILATOR] Building MIST-Q simulation model..."
	mkdir -p $(V_BUILD_DIR)
	$(VERILATOR) --Mdir "$(V_BUILD_DIR)" -o Vbench_top \
	    --cc --exe --build -O2 -fno-life --public-flat-rw -CFLAGS "-O2 -std=c++17" \
	    --top-module bench_top \
	    -I$(ROOT_DIR)/shared/three_sipp_esr/rtl \
	    -I$(ROOT_DIR)/shared/mist_es/rtl \
	    -I$(ROOT_DIR)/rtl \
	    -Wno-lint -Wno-UNOPTFLAT -Wno-fatal \
	    $(BENCH_DIR)/verilator/mist_q.vlt \
	    $(VERILATOR_SV:%=$(ROOT_DIR)/%) \
	    $(realpath $(BENCH_DIR)/$(VERILATOR_CPP))
	@echo "[VERILATOR] MIST-Q build complete: $@"

$(SIM_DIR):
	mkdir -p $@

# ---- CoreMark Target --------------------------------------------------------
COREMARK_HEX := $(BUILD_DIR)/coremark.hex
COREMARK_ELF := $(BUILD_DIR)/coremark.elf

COREMARK_SRCS_UPSTREAM := \
    $(COREMARK_SRC)/core_list_join.c \
    $(COREMARK_SRC)/core_main.c \
    $(COREMARK_SRC)/core_matrix.c \
    $(COREMARK_SRC)/core_state.c \
    $(COREMARK_SRC)/core_util.c

COREMARK_PORT := \
    $(BENCH_DIR)/coremark/port/core_portme.c

COREMARK_COMMON := \
    $(BENCH_DIR)/common/syscalls.c \
    $(BENCH_DIR)/common/printf.c \
    $(BENCH_DIR)/common/crt0.S

COREMARK_INCLUDES := \
    -I$(BENCH_DIR)/common \
    -I$(COREMARK_SRC) \
    -I$(BENCH_DIR)/coremark/port

ITERATIONS ?= 10
COREMARK_DEFINES := \
    -DITERATIONS=$(ITERATIONS) \
    -DMEM_METHOD=MEM_STATIC \
    -DMULTITHREAD=1 \
    -DUSE_FORK=0 \
    -DUSE_PTHREAD=0 \
    -DHAS_FLOAT=0 \
    -DHAS_TIME_H=0 \
    -DUSE_CLOCK=0 \
    -DHAS_STDIO=0 \
    -DHAS_PRINTF=1 \
    -DCOMPILER_FLAGS='"$(ARCH_FLAGS) -O2"' \
    -DCOMPILER_VERSION='"$($(RISCV_GCC) --version 2>/dev/null | head -1)"' \
    -DPERFORMANCE_RUN=1

COREMARK_CFLAGS := $(COMMON_CFLAGS) $(COREMARK_INCLUDES) $(COREMARK_DEFINES)

.PHONY: coremark
coremark: $(COREMARK_HEX)

$(COREMARK_HEX): $(COREMARK_ELF)
	$(OBJCOPY) -O binary $< $(BUILD_DIR)/coremark.bin
	python3 $(ROOT_DIR)/shared/sw/bin2hex.py $(BUILD_DIR)/coremark.bin $@
	$(SIZE) $<
	@echo "[COREMARK] Hex: $@"

$(COREMARK_ELF): $(COREMARK_COMMON) $(COREMARK_SRCS_UPSTREAM) $(COREMARK_PORT) $(LINK_SCRIPT) | $(BUILD_DIR)
	@echo "[COREMARK] Compiling (ITERATIONS=$(ITERATIONS))..."
	$(RISCV_GCC) $(COREMARK_CFLAGS) $(LDFLAGS)$(BUILD_DIR)/coremark.map \
	    -o $@ $(filter %.c %.S,$^) -lgcc

$(BUILD_DIR):
	mkdir -p $@

# ---- Dhrystone Target -------------------------------------------------------
DHRYSTONE_HEX := $(BUILD_DIR)/dhrystone.hex
DHRYSTONE_ELF := $(BUILD_DIR)/dhrystone.elf

DHRYSTONE_SRCS := \
    $(ROOT_DIR)/dhrystone/dhry_1.c \
    $(ROOT_DIR)/dhrystone/dhry_2.c \
    $(ROOT_DIR)/dhrystone/dhrystone_support.c \
    $(BENCH_DIR)/common/syscalls.c \
    $(BENCH_DIR)/common/printf.c \
    $(BENCH_DIR)/common/crt0.S

DHRYSTONE_INCLUDES := \
    -I$(BENCH_DIR)/common \
    -I$(ROOT_DIR)/dhrystone

NUM_RUNS ?= 1000
DHRYSTONE_DEFINES := \
    -DNUM_RUNS=$(NUM_RUNS) \
    -DTIME \
    -DRISCV \
    -Wno-implicit-int \
    -Wno-return-type \
    -Wno-implicit-function-declaration

DHRYSTONE_CFLAGS := $(COMMON_CFLAGS) $(DHRYSTONE_INCLUDES) -std=gnu99 $(DHRYSTONE_DEFINES)

.PHONY: dhrystone
dhrystone: $(DHRYSTONE_HEX)

$(DHRYSTONE_HEX): $(DHRYSTONE_ELF)
	$(OBJCOPY) -O binary $< $(BUILD_DIR)/dhrystone.bin
	python3 $(ROOT_DIR)/shared/sw/bin2hex.py $(BUILD_DIR)/dhrystone.bin $@
	$(SIZE) $<
	@echo "[DHRYSTONE] Hex: $@"

$(DHRYSTONE_ELF): $(DHRYSTONE_SRCS) $(LINK_SCRIPT) | $(BUILD_DIR)
	@echo "[DHRYSTONE] Compiling..."
	mkdir -p $(ROOT_DIR)/dhrystone/build
	$(RISCV_GCC) $(DHRYSTONE_CFLAGS) $(LDFLAGS)$(BUILD_DIR)/dhrystone.map \
	    -o $@ $(filter %.c %.S,$^) -lgcc

# ---- Run Targets ------------------------------------------------------------
TIMEOUT_CYCLES ?= 2000000000

.PHONY: run-coremark run-mist-q-coremark run-mist_q-coremark
run-coremark: run-mist-q-coremark
run-mist-q-coremark: $(SIM_BIN) $(COREMARK_HEX) | $(MISTQ_RESULTS) $(RESULTS_DIR)
	@echo "[RUN/MIST-Q] CoreMark..."
	set -o pipefail; $(SIM_BIN) --hex $(COREMARK_HEX) --name coremark \
	    --max-cycles $(TIMEOUT_CYCLES) \
	    | tee $(MISTQ_RESULTS)/coremark.log
run-mist_q-coremark: run-mist-q-coremark

.PHONY: run-dhrystone run-mist-q-dhrystone run-mist_q-dhrystone
run-dhrystone: run-mist-q-dhrystone
run-mist-q-dhrystone: $(SIM_BIN) | $(MISTQ_RESULTS) $(RESULTS_DIR)
	@set -o pipefail; HEX=$${HEX_FILE:-$(DHRYSTONE_HEX)}; \
	echo "[RUN/MIST-Q] Dhrystone ($$HEX)..."; \
	$(SIM_BIN) --hex "$$HEX" --name dhrystone \
	    --max-cycles $(TIMEOUT_CYCLES) \
	    | tee $(MISTQ_RESULTS)/dhrystone.log
run-mist_q-dhrystone: run-mist-q-dhrystone

.PHONY: run-mist-q run-mist_q run-all
run-mist-q: run-mist-q-coremark run-mist-q-dhrystone
run-mist_q: run-mist-q
run-all: run-mist-q

$(RESULTS_DIR):
	mkdir -p $@

$(MISTQ_RESULTS):
	mkdir -p $@

.PHONY: report
report: run-mist-q | $(RESULTS_DIR)
	python3 $(BENCH_DIR)/run_bench.py \
	    --results-dir $(MISTQ_RESULTS) \
	    --iterations $(ITERATIONS)

.PHONY: all
all: $(SIM_BIN) coremark dhrystone run-mist-q report

.PHONY: clean
clean:
	rm -rf $(BUILD_DIR) $(ROOT_DIR)/dhrystone/build $(RESULTS_DIR)
	echo "Cleaned benchmark artifacts."

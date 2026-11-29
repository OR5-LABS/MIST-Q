# Makefile -- top-level entry point for MIST-Q workflows

.PHONY: all sim security upriv mml cfi dhrystone coremark bench isa test clean help arch formal cocotb rand-cosim coverage

all: sim

sim:
	./build.sh sim

security:
	./build.sh security

upriv:
	./security.sh upriv

mml:
	./security.sh mml

cfi:
	./security.sh cfi

dhrystone:
	./build.sh dhrystone

coremark:
	./build.sh coremark

bench:
	$(MAKE) -C bench all

isa:
	./run_isa.sh

arch:
	$(MAKE) -C arch-test test

test:
	./run_tests.sh

clean:
	./build.sh clean
	$(MAKE) -C arch-test clean
	$(MAKE) -C bench clean
	rm -rf sim/ build/isa/ dhrystone/build/

help:
	@echo "MIST-Q Build & Test Targets:"
	@echo "  make              compile RTL & run PQC RoT smoke test (Icarus Verilog)"
	@echo "  make security     run privilege & security verification battery (U-mode, Smepmp, CFI)"
	@echo "  make upriv        run U-mode privilege boundary isolation test"
	@echo "  make mml          run Smepmp Machine-Mode Lockdown isolation test"
	@echo "  make cfi          run Control-Flow Integrity (shadow stack + landing pad) test"
	@echo "  make dhrystone    run Dhrystone 2.1 benchmark (cycle-accurate Verilator)"
	@echo "  make coremark     run CoreMark 1.0 benchmark (cycle-accurate Verilator)"
	@echo "  make bench        run full Verilator benchmark suite & report"
	@echo "  make isa          run official riscv-tests ISA suites (RV32IMAC)"
	@echo "  make arch         run the official riscv-arch-test suites (clones the suite on first use)"
	@echo "  make test         run full regression check against tests/expected.txt"
	@echo "  make clean        clean simulation & benchmark artifacts"

formal:
	chmod +x formal/run_formal.sh && ./formal/run_formal.sh

cocotb:
	mkdir -p sim
	$(MAKE) -C dv/cocotb VLT_VERSION=5.049

rand-cosim:
	python3 dv/riscv_dv/gen_and_cosim.py --seeds 5

coverage:
	./tests/run_coverage.sh


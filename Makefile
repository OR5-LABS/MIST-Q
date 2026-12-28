# Makefile -- top-level entry point for MIST-Q workflows

.PHONY: all sim security upriv mml cfi test clean help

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

test:
	./run_tests.sh

clean:
	./build.sh clean
	rm -rf sim/

help:
	@echo "MIST-Q Build & Test Targets:"
	@echo "  make              compile RTL & run PQC RoT smoke test"
	@echo "  make security     run privilege & security verification battery (U-mode, Smepmp, CFI)"
	@echo "  make upriv        run U-mode privilege boundary isolation test"
	@echo "  make mml          run Smepmp Machine-Mode Lockdown isolation test"
	@echo "  make cfi          run Control-Flow Integrity (shadow stack + landing pad) test"
	@echo "  make cfi-random   run random control-flow programs against a model"
	@echo "  make test         run full regression check against tests/expected.txt"
	@echo "  make clean        clean simulation artifacts"

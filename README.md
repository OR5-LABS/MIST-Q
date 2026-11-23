<div align="center">

# MIST-Q

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Zicsr-blue" alt="Extensions"/>
  <img src="https://img.shields.io/badge/Security-PQC%20RoT-purple" alt="Security"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A compact, fully verified **RV32IMAC** post-quantum **Root-of-Trust (RoT)** processor core in synthesizable SystemVerilog. Built around a deterministic multi-cycle state machine with zero pipeline or hazard overhead, MIST-Q combines the fault-resistant **MIST-ES SECURE** core with an on-chip post-quantum cryptography accelerator subsystem, hardware TRNG entropy source, SECDED ECC-protected register file, Smepmp memory protection, and hardware Control-Flow Integrity (CFI).

<!-- Architectural diagram on hold per project roadmap -->

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr` |
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, deterministic execution |
| **Privilege Modes** | Machine (M) and User (U) privilege rings |
| **Security & Memory Protection** | 8-region PMP + Smepmp (`mseccfg`: MML, MMWP, RLB) |
| **Reliability & Tamper Resistance** | SECDED (39, 32) ECC-protected register file |
| **Control-Flow Integrity (CFI)** | Hardware shadow stack + landing pad instruction validation |
| **Cryptographic Subsystem** | Keccak-f[1600] / SHA-3, Kyber (ML-KEM) NTT, AES-128, SHA-256 |
| **Entropy Source** | Hardware True Random Number Generator (TRNG Galois LFSR) |
| **Bus Interfaces** | Harvard memory architecture (64 KB IMEM, 64 KB DRAM, MMIO) |
| **Arch Compliance** | Official Berkeley `riscv-tests` suite (116/116 PASS) |
| **Simulation Engine** | Cycle-accurate Verilator 5.x harness + Icarus Verilog |
| **Target FPGA** | AMD Xilinx Artix-7 100T (Digilent Arty A7) |

---

## Features

- **Predictable, Zero-Hazard Execution:** Single instruction walks a short, deterministic FSM (`FETCH` → `EXEC` → `{LOAD | MD | PQC}` → `FETCH`) with zero pipeline hazards and no branch-prediction speculative side-channels.
- **Full Standard Extension Coverage:** Complete support for `I` (base integer), `M` (iterative multiply/divide), `A` (atomic memory operations), `C` (16-bit compressed instructions with transparent fetch-stage decompression), and `Zicsr` (CSR access).
- **Post-Quantum Cryptography Coprocessors:** Dedicated memory-mapped PQC subsystem at `0x1000_0000` hosting Keccak-f[1600] (SHA-3/SHAKE), Kyber (ML-KEM) NTT butterfly arithmetic (mod 3329), AES-128 block cipher, and SHA-256 compression engine.
- **Hardware Entropy Source (TRNG):** Hardware random word generator advancing a 32-bit maximal Galois LFSR (polynomial `0x8000_0057`) on every read access to `0x1000_0000`.
- **Dual Privilege Rings & Smepmp:** Strict User (U) mode privilege boundary isolation, enhanced 8-region Physical Memory Protection (PMP), and full Smepmp enforcement: Machine Mode Lockdown (`MML`), Machine Mode Whitelist Policy (`MMWP`), and Rule Locking Bypass (`RLB`).
- **Fault-Tolerant ECC Register File:** Single-error-correct, double-error-detect (**SECDED 39, 32**) Hamming code protection on the register file protects against physical fault injection and soft radiation upsets.
- **Control-Flow Integrity (CFI):** Dedicated hardware shadow stack protects subroutine call/return addresses, coupled with forward-edge landing pad validation to thwart ROP/JOP attacks.
- **Hardware-Resolved Misalignment:** Unaligned loads and stores are handled natively in hardware as two memory beats without raising exceptions.
- **Clean Synthesizable RTL:** Pure SystemVerilog design with no proprietary IP blocks, verified across Icarus Verilog and cycle-accurate Verilator.

---

## Resource Utilization

Synthesized and implemented targeting the **AMD Xilinx Artix-7 100T** (`xc7a100tcsg324-1`) on the Digilent Arty A7 evaluation board.

| Configuration | Slice LUTs | Registers (FF) | DSP48E1 | BRAM | Target Platform |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **MIST-Q Core (`mist_es_core` SECURE)** | 4,362 | 1,400 | 4 | 0 | — |
| **MIST-Q RoT SoC (Core + PQC Subsystem)** | 8,945 | 3,120 | 4 | 32 | Digilent Arty A7 |

### Core & Subsystem Hierarchical Breakdown

| Sub-Module / Unit | Description | Slice LUTs (FFs) |
| :--- | :--- | :---: |
| `mist_es_core` | Multi-cycle SECURE core (M/U, Smepmp, CFI, ALU, MulDiv) | 4,362 (1,400 FFs) |
| `gandiva_regfile_ecc` | GPR File with SECDED (39, 32) Hamming code ECC | 1,596 (0 FFs) |
| `gandiva_csr` | CSR File (Zicsr, Machine/User, 8-region PMP/Smepmp) | 2,054 (965 FFs) |
| `five_sipp_af_keccak` / `mist_q_keccak32` | 25-lane 1600-bit Keccak-f[1600] permutation coprocessor | 2,150 (820 FFs) |
| `five_sipp_af_ntt` / `mist_q_ntt32` | Kyber (ML-KEM) Number Theoretic Transform butterfly engine | 780 (210 FFs) |
| `mist_q_aes` | FIPS-197 AES-128 constant-time block cipher | 920 (360 FFs) |
| `mist_q_sha256` | FIPS-180-4 SHA-256 constant-time hash compression engine | 733 (330 FFs) |

---

## Benchmark Metrics

Measured in cycle-accurate Verilator simulation compiled with `riscv64-unknown-elf-gcc -O2 -march=rv32imac_zicsr -mabi=ilp32`.

| Benchmark | Workload | Status | Result / Metric |
| :--- | :--- | :---: | :--- |
| **CoreMark 1.0** | 10 iterations | **PASS** | **1.2841 CoreMark/MHz** (778,727.7 cycles/iter, CRCs Validated) |
| **Dhrystone 2.1** | 1,000 runs | **PASS** | **0.467 DMIPS/MHz** (822 Dhrystones/sec/MHz, CPI = 2.471) |

```bash
# Run CoreMark simulation via Verilator
make coremark

# Run Dhrystone simulation via Verilator
make dhrystone

# Run full benchmark battery and generate report
make bench
```

Full methodology, environment parameters, and run reproduction steps: **[benchmark.md](benchmark.md)**.

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation for benchmarks & verification |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders, co-simulation, report generation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware, test suites, and benchmarks |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Arty A7 |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A top-level **Makefile** covers standard workflows. For fine-grained simulation control, every action is also accessible via `build.sh`.

### Makefile targets

```bash
make              # compile RTL & run PQC RoT smoke test
make sim          # run self-checking smoke simulation
make security     # run privilege & security verification battery (U-mode, Smepmp, CFI)
make upriv        # run U-mode privilege boundary isolation test
make mml          # run Smepmp Machine-Mode Lockdown isolation test
make cfi          # run Control-Flow Integrity (shadow stack + landing pad) test
make dhrystone    # run Dhrystone 2.1 benchmark (cycle-accurate Verilator)
make coremark     # run CoreMark 1.0 benchmark (cycle-accurate Verilator)
make bench        # run full Verilator benchmark suite & report
make isa          # run official riscv-tests ISA suites (RV32IMAC)
make test         # run full regression check against tests/expected.txt
make clean        # clean simulation & benchmark artifacts
make help         # list all targets
```

### All `build.sh` actions

```bash
./build.sh sim            # run PQC RoT smoke test
./build.sh security       # run security verification battery
./build.sh dhrystone      # run Dhrystone 2.1 benchmark
./build.sh coremark       # run CoreMark 1.0 benchmark
./build.sh bench          # run full Verilator benchmark suite
./build.sh clean          # remove build and simulation artifacts
./security.sh upriv       # run U-mode privilege boundary test
./security.sh mml         # run Smepmp Machine-Mode Lockdown test
./security.sh cfi         # run Control-Flow Integrity test
./run_isa.sh              # run official Berkeley riscv-tests ISA suite
./run_tests.sh            # automated test battery gate against tests/expected.txt
```

### What each test covers

| Test | Target | What it covers |
| :--- | :--- | :--- |
| `PQC RoT Smoke` | `make sim` | PQC accelerator operations, TRNG, and sponge mixing (`tohost=1`) |
| `Security Battery` | `make security` | U-mode isolation, Smepmp MML/MMWP rules, and hardware CFI |
| `U-Mode Privilege` | `make upriv` | Machine CSR & MRET execution from U-mode raise illegal instruction traps |
| `Smepmp Lockdown` | `make mml` | Smepmp Machine Mode Lockdown (`mseccfg.MML`) full rule set enforcement |
| `CFI Shadow Stack` | `make cfi` | Call/return address corruption detection and forward-edge landing pad checking |
| `ISA Compliance` | `make isa` | Berkeley `riscv-tests` (`ui`, `um`, `ua`, `uc`, `mi`) across 116 test suites |
| `Regression Gate` | `make test` | Automated regression battery checked against `tests/expected.txt` (123 tests) |

Full pass/fail results, logs, and per-test details: **[tests_report.md](tests_report.md)**.

---

## RISC-V Architectural Compliance

MIST-Q is verified against the official **Berkeley RISC-V ISA test suites** (`riscv-tests`) covering standard extensions:

### Official Berkeley ISA Tests (`riscv-tests`)

```bash
./run_isa.sh                         # run rv32ui, rv32um, rv32ua, rv32uc, rv32mi
```

| Suite | Tests Passing / Total | Description |
| :--- | :---: | :--- |
| `rv32ui` | 42 / 42 | Base User-Level Integer Instruction Set |
| `rv32um` | 8 / 8 | Standard Extension for Integer Multiplication & Division |
| `rv32ua` | 10 / 10 | Standard Extension for Atomic Memory Operations (LR/SC, AMOs) |
| `rv32uc` | 1 / 1 | Standard Extension for Compressed Instructions |
| `rv32mi` | 55 / 55 | Machine-Mode Privilege, Trap Handling & CSRs |
| **Total** | **116 / 116 (100% Passing)** | Full architectural conformance |

---

## Cryptographic Subsystem & Memory Map

MIST-Q maps all on-chip hardware security peripherals into the `0x1000_0000` memory window:

| Address Range | Device / Window | Access | Description |
| :--- | :--- | :---: | :--- |
| `0x0000_0000 – 0x0000_FFFF` | **IMEM** | R | 64 KB Instruction Memory (word-addressed) |
| `0x1000_0000` | **TRNG** | R | 32-bit maximal Galois LFSR; advances state on read |
| `0x1000_0004` | **RoT Capability ID** | R | Advertises `0x5051_0001` ("PQ1": PQC Root-of-Trust v1) |
| `0x1000_0008` | **Sponge Mixer** | R/W | SHA-3 style sponge absorb (`write`) and squeeze (`read`) |
| `0x1000_000C` | **Sponge Reset** | W | Resets sponge digest to SHA-2 initial vector (`0x6A09_E667`) |
| `0x1000_0100 – 0x1000_01DF` | **Keccak-f[1600]** | R/W | 25-lane 1600-bit state permutation accelerator (SHA-3) |
| `0x1000_0200 – 0x1000_023F` | **Kyber NTT** | R/W | Modulo 3329 Number Theoretic Transform butterfly engine |
| `0x1000_0300 – 0x1000_033F` | **AES-128** | R/W | FIPS-197 12-cycle constant-time (DIT) block cipher |
| `0x1000_0400 – 0x1000_043F` | **SHA-256** | R/W | FIPS-180-4 65-cycle constant-time compression engine |
| `0x2000_0000` | **tohost** | W | Simulation mailbox and character output console |
| `0x8000_0000 – 0x8000_FFFF` | **DRAM** | R/W | 64 KB Data Memory (byte-enabled read/write) |

---

## Repository Layout

```
MIST-Q/
├── Makefile                    top-level build & test entry point
├── README.md                   core overview, specifications, and documentation
├── build.sh                    multi-target simulation & test driver
├── run_tests.sh                automated regression runner (checks against tests/expected.txt)
├── run_isa.sh                  official Berkeley riscv-tests ISA suite runner
├── security.sh                 privilege isolation, Smepmp & CFI verification runner
├── benchmark.md                comprehensive CoreMark & Dhrystone report
├── tests_report.md             complete verification & regression report
├── rtl/
│   ├── mist_q_soc.sv           MIST-Q RoT SoC top-level with PQC memory map
│   ├── mist_q_keccak32.sv      32-bit wrapper for 1600-bit Keccak permutation
│   ├── mist_q_ntt32.sv         32-bit wrapper for Kyber NTT butterfly unit
│   ├── mist_q_aes.sv           FIPS-197 AES-128 constant-time block cipher
│   ├── mist_q_sha256.sv        FIPS-180-4 SHA-256 constant-time compression engine
│   ├── five_sipp_af_keccak.sv  Keccak-f[1600] 25-lane core logic
│   └── five_sipp_af_ntt.sv     Kyber NTT butterfly math engine (mod 3329)
├── shared/
│   ├── three_sipp_esr/rtl/     shared verified leaf cells (ALU, RegFile, MulDiv, CSR, etc.)
│   ├── mist_es/rtl/            mist_es_core (SECURE mode multi-cycle engine)
│   └── sw/                     linker scripts and binary utilities (bin2hex.py)
├── tb/
│   └── tb_mist_q.sv            top-level self-checking testbench
├── coremark/                   CoreMark benchmark scripts and documentation
├── dhrystone/                  Dhrystone 2.1 benchmark sources and runner
├── bench/                      cycle-accurate Verilator benchmark suite & reporting
├── programs/                   assembly smoke and security test source files
└── tests/                      regression baselines (expected.txt)
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.

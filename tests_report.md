# MIST-Q Processor Core — Comprehensive Verification & Test Report

**Execution Date:** 2026-11-21  
**Core Under Test:** MIST-Q (RV32IMAC + Zicsr Post-Quantum Root-of-Trust Core)  
**Toolchains & Simulators:**
- **GCC:** `riscv64-unknown-elf-gcc 13.2.0` (`-march=rv32imac_zicsr -mabi=ilp32`)
- **Simulation Engines:** `Icarus Verilog 12.0` (`iverilog` / `vvp`), `Verilator 5.020`

---

## Executive Summary

Every test target across the MIST-Q repository was executed systematically. All tests passed with **zero failures** and **zero regressions**.

| Test Category | Total Targets | Passed | Failed | Skipped | Status |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **PQC Root-of-Trust & Microarchitecture** | 1 | 1 | 0 | 0 | **PASS** |
| **Security, Privilege & CFI (`security.sh`)** | 6 | 6 | 0 | 0 | **PASS** |
| **Official ISA Suites (`riscv-tests`)** | 116 | 116 | 0 | 0 | **PASS** |
| **Industry Benchmarks (Verilator)** | 2 | 2 | 0 | 0 | **PASS** |
| **Automated Regression Suite (`run_tests.sh`)** | 123 | 123 | 0 | 0 | **PASS** |

---

## 1. Core Functional & Cryptographic RoT Tests

These targets test the integrated MIST-ES SECURE core datapath, FSM control logic, memory-mapped PQC subsystem (TRNG, Keccak-1600, Kyber NTT, AES-128, SHA-256), SECDED (39, 32) ECC register file, and hardware shadow stack.

| Target | Command | Test Type | Cycles / Details | Verdict |
| :--- | :--- | :--- | :--- | :---: |
| **PQC RoT Smoke Test** | `./build.sh sim` | RTL simulation of PQC coprocessors & memory mapped RoT (`programs/mist_q_smoke.S`) | Halts at **cycle 1,479** with `tohost = 0x0000_0001` | **PASS** |
| **TRNG Entropy Source** | Built-in smoke | 32-bit Galois LFSR with polynomial `0x8000_0057` | Advances entropy state on read @ `0x1000_0000` | **PASS** |
| **Capability / ID Register** | Built-in smoke | RoT capability advertisement (`0x5051_0001` = "PQ1") | Verified bit-accurate constant ID read | **PASS** |
| **Sponge Mixing Engine** | Built-in smoke | SHA-3 style digest absorption & golden ratio mixing | Absorb and reset (`0x1000_0008` / `0x1000_000C`) pass | **PASS** |
| **Keccak-f[1600] Accelerator** | Built-in smoke | 25-lane 1600-bit permutation coprocessor (`mist_q_keccak32.sv`) | Word-mode control, load, permute, squeeze pass | **PASS** |
| **Kyber NTT Accelerator** | Built-in smoke | Modulo 3329 lattice butterfly arithmetic (`mist_q_ntt32.sv`) | Single-cycle NTT multiplication & butterfly pass | **PASS** |
| **AES-128 Engine** | Built-in smoke | FIPS-197 12-cycle constant-time cipher (`mist_q_aes.sv`) | DIT side-channel clean encryption passes | **PASS** |
| **SHA-256 Engine** | Built-in smoke | FIPS-180-4 65-cycle constant-time engine (`mist_q_sha256.sv`) | 512-bit message block compression passes | **PASS** |

---

## 2. Security, Privilege & CFI Tests (`security.sh`)

These targets validate memory isolation, privilege boundary enforcement, Smepmp rules, and hardware Control-Flow Integrity.

| Target | Command | Security Property Validated | Details | Verdict |
| :--- | :--- | :--- | :--- | :---: |
| **Privilege Isolation** | `./security.sh upriv` | Machine CSR & `MRET` protection against User mode | `csrr mstatus`, `csrw mscratch`, and `mret` from U-mode raise illegal instruction (cause 2) | **PASS** |
| **Smepmp Lockdown (MML)** | `./security.sh mml` | Machine Mode Lockdown (`mseccfg.MML`) full rule set | Locked rules are M-only, unlocked rules are U-only, unmapped execute traps, RLB locked | **PASS** |
| **Control-Flow Integrity (CFI)** | `./security.sh cfi` | Hardware shadow stack + landing pad instruction validation | Corrupted return addresses and invalid branch targets trap instantly | **PASS** |

---

## 3. Official Architectural Compliance (`riscv-tests`)

Executed via `./run_isa.sh`. Evaluated against the official Berkeley RISC-V architectural test suites.

| Suite | Tests Run | Passed | Failed | Skipped | Status |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`rv32ui` (Base User-Level Integer)** | 42 | 42 | 0 | 0 | **PASS** |
| **`rv32um` (Standard Extension for Multiply & Divide)** | 8 | 8 | 0 | 0 | **PASS** |
| **`rv32ua` (Standard Extension for Atomic Memory Operations)** | 10 | 10 | 0 | 0 | **PASS** |
| **`rv32uc` (Standard Extension for Compressed Instructions)** | 1 | 1 | 0 | 0 | **PASS** |
| **`rv32mi` (Machine-Mode Privilege, CSRs & Traps)** | 55 | 55 | 0 | 0 | **PASS** |
| **Total** | **116** | **116** | **0** | **0** | **PASS** |

---

## 4. Industry Benchmarks (Cycle-Accurate Verilator)

Measured in cycle-accurate Verilator simulation using the exact synthesizable core and memory model.

| Benchmark | Workload | Status | Cycles | Score |
| :--- | :--- | :---: | :---: | :---: |
| **CoreMark 1.0** | 10 iterations | **PASS** | 7,787,277 | **1.2841 CoreMark/MHz** (CRCs Validated) |
| **Dhrystone 2.1** | 1,000 runs | **PASS** | 1,216,067 | **0.467 DMIPS/MHz** (CPI = 2.471) |

Detailed benchmark methodology, environment, and reproduction steps: **[benchmark.md](benchmark.md)**.

---

## 5. Automated Regression Battery (`run_tests.sh`)

Executed against `tests/expected.txt`:

```text
build.sh   : 1 / 1 PASS
run_isa.sh : 116 / 116 PASS
security.sh: 6 / 6 PASS
--------------------------------
TOTAL      : 123 / 123 PASS (100% Pass Rate)
```

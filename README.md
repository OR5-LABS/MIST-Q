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

A compact **RV32IMAC** post-quantum **Root-of-Trust (RoT)** core written in SystemVerilog. Built around a deterministic multi-cycle state machine with zero pipeline or hazard overhead, it combines the fault-resistant **MIST-ES SECURE** core with an on-chip post-quantum cryptography accelerator subsystem, a hardware TRNG, a SECDED ECC-protected register file, Smepmp memory protection, and hardware Control-Flow Integrity (CFI).

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr` |
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, deterministic |
| **Privilege Modes** | Machine (M) and User (U) |
| **Security & Memory Protection** | 8-region PMP + Smepmp (`mseccfg`: MML, MMWP, RLB) |
| **Reliability** | SECDED (39, 32) ECC-protected register file |
| **Control-Flow Integrity** | Hardware shadow stack + landing pad validation |
| **Cryptographic Subsystem** | Keccak-f[1600] / SHA-3, Kyber (ML-KEM) NTT, AES-128, SHA-256 |
| **Entropy Source** | Hardware TRNG (Galois LFSR) |
| **Bus Interfaces** | Harvard memory architecture (64 KB IMEM, 64 KB DRAM, MMIO) |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Predictable, Zero-Hazard Execution:** Single instruction walks a short FSM (`FETCH` → `EXEC` → `{LOAD | MD | PQC}` → `FETCH`) with zero pipeline hazards and no speculative side-channels
- **Full Standard Extension Coverage:** Complete support for `I`, `M`, `A` (atomics), `C` (16-bit compressed instructions), and `Zicsr`
- **Post-Quantum Crypto Coprocessors:** Memory-mapped subsystem at `0x1000_0000` hosting Keccak-f[1600] (SHA-3/SHAKE), Kyber (ML-KEM) NTT butterfly arithmetic (mod 3329), AES-128, and SHA-256
- **Hardware TRNG:** 32-bit maximal Galois LFSR (polynomial `0x8000_0057`) that advances on every read of `0x1000_0000`
- **Dual Privilege Rings & Smepmp:** User-mode isolation with an 8-region PMP and full Smepmp rules: Machine Mode Lockdown (`MML`), Machine Mode Whitelist Policy (`MMWP`), and Rule Locking Bypass (`RLB`)
- **ECC Register File:** SECDED (39, 32) Hamming protection against fault injection and soft radiation upsets
- **Control-Flow Integrity:** Hardware shadow stack for call/return addresses plus forward-edge landing pad validation to thwart ROP/JOP attacks
- **Hardware-Resolved Misalignment:** Unaligned loads and stores are handled natively in hardware as two memory beats without raising exceptions
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, verified across Icarus Verilog and Verilator

---

## Resource Utilization

Synthesized and implemented using **AMD Vivado** targeting the **Arty A7-100T** (`xc7a100tcsg324-1`) evaluation board.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **MIST-Q Core** (OOC) | 12,664 | 5 | 13 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T**.

| Benchmark | FPGA (Arty A7-100T @ 25 MHz) |
| :--- | :--- |
| **CoreMark 1.0** (10 iter) | **1.31 CoreMark/MHz** |
| **Dhrystone 2.1** (1,000 runs) | **0.462 DMIPS/MHz** |

Detailed results: **[tests.md](tests.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders and co-simulation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware and test programs |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Digilent Arty A7-100T (xc7a100tcsg324-1) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers the most common workflows. For fine-grained control every action is also available directly through `build.sh`.

### Makefile targets

```bash
make              # compile RTL + run PQC RoT smoke test
make security     # privilege & security battery (U-mode, Smepmp, CFI)
make upriv        # U-mode privilege boundary isolation test
make mml          # Smepmp Machine-Mode Lockdown test
make cfi          # Control-Flow Integrity (shadow stack + landing pad) test
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All `build.sh` actions

```bash
./build.sh sim        # PQC RoT smoke test
./build.sh security   # security verification battery
./build.sh clean      # remove build artifacts
./security.sh upriv   # U-mode privilege boundary test
./security.sh mml     # Smepmp Machine-Mode Lockdown test
./security.sh cfi     # Control-Flow Integrity test
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

For in depth results and per-test details: **[tests.md](tests.md)**.

---

## Cryptographic Subsystem & Memory Map

MIST-Q maps all on-chip security peripherals into the `0x1000_0000` memory window:

| Address Range | Device / Window | Access | Description |
| :--- | :--- | :---: | :--- |
| `0x0000_0000 – 0x0000_FFFF` | **IMEM** | R | 64 KB Instruction Memory (word-addressed) |
| `0x1000_0000` | **TRNG** | R | 32-bit maximal Galois LFSR; advances state on read |
| `0x1000_0004` | **RoT Capability ID** | R | Advertises `0x5051_0001` ("PQ1": PQC Root-of-Trust v1) |
| `0x1000_0008` | **Sponge Mixer** | R/W | SHA-3 style sponge absorb (`write`) and squeeze (`read`) |
| `0x1000_000C` | **Sponge Reset** | W | Resets sponge digest to SHA-2 initial vector (`0x6A09_E667`) |
| `0x1000_0100 – 0x1000_01DF` | **Keccak-f[1600]** | R/W | 25-lane 1600-bit state permutation accelerator (SHA-3), fixed 24 rounds |
| `0x1000_0200 – 0x1000_023F` | **Kyber NTT** | R/W | Modulo 3329 Number Theoretic Transform butterfly engine (combinational, fixed latency) |
| `0x1000_0300 – 0x1000_033F` | **AES-128** | R/W | FIPS-197 12-cycle constant-time block cipher |
| `0x1000_0400 – 0x1000_043F` | **SHA-256** | R/W | FIPS-180-4 65-cycle constant-time compression engine |
| `0x2000_0000` | **tohost** | W | Simulation mailbox and character output console |
| `0x8000_0000 – 0x8000_FFFF` | **DRAM** | R/W | 64 KB Data Memory (byte-enabled read/write) |

---

## Repository Layout

```
MIST-Q/
├── Makefile                    top-level build & test entry point
├── build.sh                    multi-target simulation & test driver
├── security.sh                 privilege isolation, Smepmp & CFI runner
├── tests.md                    comprehensive verification & test report
├── rtl/
│   ├── mist_q_soc.sv           RoT SoC top-level with PQC memory map
│   ├── mist_q_keccak32.sv      32-bit wrapper for the Keccak permutation
│   ├── mist_q_ntt32.sv         32-bit wrapper for the Kyber NTT butterfly
│   ├── mist_q_aes.sv           AES-128 constant-time block cipher
│   ├── mist_q_sha256.sv        SHA-256 constant-time compression engine
│   ├── five_sipp_af_keccak.sv  Keccak-f[1600] 25-lane core logic
│   └── five_sipp_af_ntt.sv     Kyber NTT butterfly math engine (mod 3329)
├── shared/                     MIST-ES SECURE core, shared leaf cells, linker scripts
├── tb/                         testbenches
├── tests/                      regression test baseline (expected.txt)
└── programs/                   assembly smoke and security test sources
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.

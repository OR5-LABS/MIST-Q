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

A compact **RV32IMAC** post-quantum **Root-of-Trust (RoT)** core: the **MIST-ES SECURE** core combined with cryptographic accelerators and control-flow integrity.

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
| **Random numbers** | Pseudo-random generator (32-bit LFSR with a fixed seed). **No entropy source**: never use it for keys |
| **Bus Interfaces** | Harvard memory architecture (64 KB IMEM, 64 KB DRAM, MMIO) |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Control-flow integrity:** the shadow stack protects return addresses, landing pads protect indirect jumps
- **Smepmp rules:** Machine Mode Lockdown (`MML`), Machine Mode Whitelist Policy (`MMWP`), Rule Locking Bypass (`RLB`)
- **Misaligned loads and stores** complete in hardware as two memory accesses, without a trap
- **Plain SystemVerilog** without proprietary IP

---

## Resource Utilization

Synthesized and implemented using **AMD Vivado** for the `xc7a100tcsg324-1`.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **MIST-Q Core** (OOC) | 12,664 | 5 | 13 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T**.

| Benchmark | At 25 MHz |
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
| **Vivado** | 2023.2 *(optional)* | FPGA builds |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

```bash
./build.sh sim        # PQC RoT smoke test
./build.sh security   # security verification battery
./build.sh clean      # remove build artifacts
./security.sh upriv   # U-mode privilege boundary test
./security.sh mml     # Smepmp Machine-Mode Lockdown test
./security.sh cfi     # Control-Flow Integrity test
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

---

## Cryptographic Subsystem & Memory Map

MIST-Q maps all on-chip security peripherals into the `0x1000_0000` memory window:

| Address Range | Device / Window | Access | Description |
| :--- | :--- | :---: | :--- |
| `0x0000_0000 – 0x0000_FFFF` | **IMEM** | R | 64 KB Instruction Memory (word-addressed) |
| `0x1000_0000` | **PRNG** | R | 32-bit Galois LFSR with a fixed seed, predictable; advances on read |
| `0x1000_0004` | **RoT Capability ID** | R | Advertises `0x5051_0001` ("PQ1": PQC Root-of-Trust v1) |
| `0x1000_0008` | **Word mixer** | R/W | Mixes written words into a 32-bit value; not a cryptographic hash |
| `0x1000_000C` | **Mixer reset** | W | Sets the mixer to `0x6A09_E667` |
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
├── rtl/
│   ├── mist_q_soc.sv           RoT SoC top-level with PQC memory map
│   ├── mist_q_keccak32.sv      32-bit wrapper for the Keccak permutation
│   ├── mist_q_ntt32.sv         32-bit wrapper for the Kyber NTT butterfly
│   ├── mist_q_aes.sv           AES-128 constant-time block cipher
│   └── mist_q_sha256.sv        SHA-256 constant-time compression engine
├── shared/                     MIST-ES SECURE core, 5-SIPP-AF PQC blocks, shared leaf cells, linker scripts
├── tb/                         testbenches
├── tests/                      regression test baseline (expected.txt)
└── programs/                   assembly smoke and security test sources
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.

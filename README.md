<div align="center">

# MIST-Q

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMACB-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Zcb%20%7C%20Zicond%20%7C%20Zkne-blue" alt="Extensions"/>
  <img src="https://img.shields.io/badge/Security-PQC%20RoT-purple" alt="Security"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A compact **RV32IMACB** post-quantum **Root-of-Trust (RoT)** core: the **MIST-ES SECURE** core combined with cryptographic accelerators and control-flow integrity.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMACB_Zicsr_Zifencei_Zicntr_Zbc_Zcb_Zicond_Zkne` |
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, deterministic |
| **Privilege Modes** | Machine (M) and User (U) |
| **Security & Memory Protection** | 8-region PMP + Smepmp (`mseccfg`: MML, MMWP, RLB) |
| **Reliability** | Register file with SECDED (39, 32) ECC; corrects single-bit errors |
| **Control-Flow Integrity** | Hardware shadow stack and landing pads (custom, see below) |
| **Cryptographic Subsystem** | Keccak-f[1600] for SHA-3, Kyber (ML-KEM) NTT butterfly, AES-128 encryption, SHA-256 of one block |
| **Random numbers** | Pseudo-random generator (32-bit LFSR with a fixed seed). **No entropy source**: never use it for keys |
| **Bus Interfaces** | Harvard memory architecture (32 KB IMEM, 32 KB DRAM, MMIO) |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **PMP check of every word** of an instruction fetch, load, store or atomic, before any memory access
- **Control-flow integrity:** the shadow stack protects return addresses, landing pads protect indirect jumps
- **SHA-256 instructions** (`sha256sig0/1`, `sha256sum0/1`), and `brev8`, `pack`, `packh` of Zbkb
- **Smepmp rules:** Machine Mode Lockdown (`MML`), Machine Mode Whitelist Policy (`MMWP`), Rule Locking Bypass (`RLB`)
- **Misaligned loads and stores** complete in hardware as two memory accesses, without a trap
- **Plain SystemVerilog** without proprietary IP

---

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference) | **275 / 275** |
| Random programs compared with Spike | 2,287,482 instructions, 0 differences |
| Formal proof: no access that the PMP or Smepmp rules deny | proved |
| Upstream `riscv-tests` | 109 / 110; the other one tests trigger registers |
| Crypto blocks against NIST, OpenSSL and hashlib vectors | 11,820 vectors, 0 wrong |

Details: [tests.md](tests.md).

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
./run_arch.sh         # privileged rules, atomics, control-flow integrity, crypto vectors
./run_debug.sh        # debug module
./run_rvfi.sh         # retirement trace
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

---

## Control-Flow Integrity

Off after reset. Software sets bit 10 of `mseccfg` to enable it; the bit then stays set until reset.
It is a custom feature, not the ratified Zicfiss and Zicfilp extensions.

- A call (`jal` or `jalr` that writes `x1` or `x5`) stores its return address on a shadow stack that software cannot reach. A return (`jalr` from `x1` or `x5`) to any other address traps.
- The target of any other `jalr`, indirect calls included, must be a landing pad: `auipc x0, <any>`.
- A violation raises exception 18 with `mtval` = 2 (return address) or 1 (landing pad).
- The shadow stack holds 64 addresses. Code with more nested calls must not enable the checks.

---

## Cryptographic Subsystem & Memory Map

MIST-Q maps all on-chip security peripherals into the `0x1000_0000` memory window:

| Address Range | Device / Window | Access | Description |
| :--- | :--- | :---: | :--- |
| `0x0000_0000 – 0x0000_7FFF` | **IMEM** | R | 32 KB instruction memory |
| `0x1000_0000` | **PRNG** | R | 32-bit Galois LFSR with a fixed seed, predictable; advances on read |
| `0x1000_0004` | **RoT Capability ID** | R | Advertises `0x5051_0001` ("PQ1": PQC Root-of-Trust v1) |
| `0x1000_0008` | **Word mixer** | R/W | Mixes written words into a 32-bit value; not a cryptographic hash |
| `0x1000_000C` | **Mixer reset** | W | Sets the mixer to `0x6A09_E667` |
| `0x1000_0100 – 0x1000_01DF` | **Keccak-f[1600]** | R/W | 25-lane 1600-bit state permutation accelerator (SHA-3), fixed 24 rounds |
| `0x1000_0200 – 0x1000_023F` | **Kyber NTT** | R/W | One butterfly of the number theoretic transform modulo 3329 (combinational, fixed latency) |
| `0x1000_0300 – 0x1000_033F` | **AES-128** | R/W | FIPS-197 encryption of one block, 11 cycles for every input |
| `0x1000_0400 – 0x1000_043F` | **SHA-256** | R/W | FIPS-180-4 hash of one 512-bit block (messages up to 55 bytes), 64 cycles for every input |
| `0x2000_0000` | **tohost** | W | Simulation mailbox and character output console |
| `0x8000_0000 – 0x8000_7FFF` | **DRAM** | R/W | 32 KB data memory (byte-enabled read/write) |

---

## Repository Layout

```
MIST-Q/
├── rtl/
│   ├── mist_q_soc.sv           SoC: core, memories, security block
│   ├── mist_q_pqc.sv           security block: address decoding of the units below, PRNG
│   ├── mist_q_keccak32.sv      32-bit wrapper for the Keccak permutation
│   ├── mist_q_ntt32.sv         32-bit wrapper for the Kyber NTT butterfly
│   ├── mist_q_aes.sv           AES-128 constant-time block cipher
│   └── mist_q_sha256.sv        SHA-256 constant-time compression engine
├── shared/                     MIST-ES SECURE core, 5-SIPP-AF PQC blocks, shared leaf cells, linker scripts
├── tb/                         testbenches
├── tests/                      regression list (expected.txt), crypto vectors, formal proof
├── verif/                      architecture tests and comparison with Spike: set-up and results
└── programs/                   assembly smoke and security test sources
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.

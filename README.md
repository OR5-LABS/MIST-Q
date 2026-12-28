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
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, one instruction at a time |
| **Privilege Modes** | Machine (M) and User (U) |
| **Security & Memory Protection** | 8-region PMP + Smepmp (`mseccfg`: MML, MMWP, RLB) |
| **Reliability** | Register file with SECDED (39, 32) ECC; corrects single-bit errors |
| **Control-Flow Integrity** | Hardware shadow stack and landing pads (custom, see below) |
| **Cryptographic Subsystem** | Keccak-f[1600] for SHA-3, Kyber (ML-KEM) NTT butterfly, AES-128 encryption, SHA-256 of one block |
| **Random numbers** | Pseudo-random generator (32-bit LFSR with a fixed seed). **No entropy source**: never use it for keys |
| **Interrupts** | Machine timer, software and external |
| **Bus Interfaces** | Separate instruction and data ports for synchronous memories, with a wait input |
| **Debug** | RISC-V debug port: halt, resume, single step, register, CSR and memory access |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **PMP check of every word** of an instruction fetch, load, store or atomic. The data bus sees an access only after the decision; a denied instruction has no effect
- **Control-flow integrity:** the shadow stack protects return addresses, landing pads protect indirect jumps
- **SHA-256 instructions** (`sha256sig0/1`, `sha256sum0/1`), and `brev8`, `pack`, `packh` of Zbkb
- **Smepmp rules:** Machine Mode Lockdown (`MML`), Machine Mode Whitelist Policy (`MMWP`), Rule Locking Bypass (`RLB`)
- **Misaligned loads and stores** complete in hardware as two memory accesses, without a trap
- **Plain SystemVerilog** without proprietary IP

---

## Performance

Measured on a Digilent Arty A7-100T, code and data in on-chip block RAM, all security functions built in, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; Dhrystone is built without inlining.

| Benchmark | 100 MHz |
| :--- | :---: |
| CoreMark, `rv32im` | **164.6 CoreMark**, 1.646 CoreMark/MHz |
| Dhrystone 2.1 | **63.9 DMIPS**, 0.639 DMIPS/MHz |

Board logs and the steps to reproduce the scores: [fpga/arty_bench/](fpga/arty_bench/).

---

## FPGA Implementation

Placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade), in the benchmark SoC.

| | Core | Security block |
| :--- | :---: | :---: |
| Clock (timing met) | 100 MHz | 100 MHz |
| LUTs | 5,149 | 5,346 |
| Registers | 1,457 | 3,459 |
| DSP blocks | 4 | 1 |
| Block RAM (18 Kbit) | 1, for the shadow stack | 10, for the AES tables |

---

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference) | **275 / 275** |
| Random programs compared with Spike | 17,005,736 instructions, 0 differences |
| Random calls, returns and indirect jumps compared with a model of the control-flow checks | 3,058,563 instructions, 0 differences |
| Formal proof: no access that the PMP or Smepmp rules deny | proved |
| Upstream `riscv-tests` | 109 / 110; the other one tests trigger registers |
| Crypto blocks against NIST, OpenSSL and hashlib vectors | 11,820 vectors, 0 wrong |

Details: [tests.md](tests.md).

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Python** | 3.10 or later | Test-program builders |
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
./run_cfi.sh          # control-flow integrity: random programs against a model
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
- With the checks on, a return takes two more clock cycles.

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
| `0x1000_0200 – 0x1000_023F` | **Kyber NTT** | R/W | One butterfly of the number theoretic transform modulo 3329, fixed latency; the core can read the result with its next instruction |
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
├── shared/                     MIST-ES scalar core, 5-SIPP-AF PQC blocks, linker scripts
├── tb/                         testbenches
├── tests/                      regression list (expected.txt), crypto vectors, formal proof
├── verif/                      architecture tests, comparison with Spike, control-flow model: set-up and results
├── fpga/                       benchmark SoC for the Arty A7-100T
└── programs/                   assembly smoke and security test sources
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.

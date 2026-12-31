<div align="center">

# MIST-Q

**An RV32IMACB multi-cycle core with memory protection, control-flow integrity and hardware units for Keccak, the ML-KEM butterfly, AES-128 and SHA-256**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMACB-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Pipeline-Multi--cycle-purple" alt="Pipeline"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-1.65-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-0.64-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-100%20MHz-0969da" alt="Artix-7 clock"/>
  <a href="https://github.com/OR5-LABS/MIST-Q/actions/workflows/ci.yml"><img src="https://github.com/OR5-LABS/MIST-Q/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen" alt="or5.org"/></a>
</p>

</div>

![Block diagram of MIST-Q: core with memory protection and control-flow checks, and the cryptographic units](diagram.svg)

## Overview

MIST-Q joins the MIST-ES core, with User mode, physical memory protection and control-flow integrity, to a block of memory-mapped
cryptographic units. The units compute the Keccak-f[1600] permutation, one NTT butterfly of ML-KEM (Kyber), AES-128 encryption and
SHA-256 of one block; software builds the algorithms from them.

| | |
| :--- | :--- |
| **ISA** | `RV32IMACB_Zicsr_Zifencei_Zbc_Zcb_Zicond_Zkne`, counters `cycle` and `instret`, `sha256sig0/1`, `sha256sum0/1`, `brev8`, `pack`, `packh` |
| **Microarchitecture** | Multi-cycle, one instruction at a time |
| **Memory protection** | 8 PMP regions with Smepmp (`mseccfg`: MML, MMWP, RLB) |
| **Control-flow integrity** | Shadow stack for return addresses, landing pads for indirect jumps; enabled with bit 10 of `mseccfg` |
| **Cryptographic units** | Keccak-f[1600], ML-KEM butterfly, AES-128 encryption, SHA-256 of one block |
| **Register file** | SECDED (39, 32) code, corrects single-bit errors |
| **Privilege modes** | Machine (M) and User (U) |
| **Interrupts** | Machine timer, software and external inputs of the core |
| **Memory interface** | Separate synchronous instruction and data ports with a wait input |
| **Debug** | Debug port: halt, resume, single step, register and CSR access; JTAG debug module in `shared/` |
| **Target FPGA** | Digilent Arty A7-100T |

## Features

- **PMP check of every word** of a fetch, load, store or atomic; the data bus sees an access after the decision
- **Smepmp rules:** Machine Mode Lockdown, Machine Mode Whitelist Policy, Rule Locking Bypass
- **Shadow stack:** 64 return addresses; a return to another address traps
- **Landing pads:** the target of an indirect jump is `auipc x0, <any>`, else the jump traps
- **Fixed cycle counts:** each cryptographic unit takes the same number of cycles for every input
- **Misaligned loads and stores** complete in hardware
- **Plain SystemVerilog** without proprietary IP

## Performance

All security functions built in. Measured on the Digilent Arty A7-100T with code and data in on-chip block RAM, GCC 14.2.0. Benchmark design and commands: [fpga/arty_bench](fpga/arty_bench/).

| Benchmark | Per MHz | At 100 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | **1.646 CoreMark/MHz** | 164.6 CoreMark |
| Dhrystone 2.1 | **0.639 DMIPS/MHz** | 63.9 DMIPS |

## FPGA Implementation

In the benchmark SoC, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1`.

| | Core | Security block |
| :--- | :---: | :---: |
| Clock | 100 MHz | 100 MHz |
| LUTs | 5,149 | 5,346 |
| Registers | 1,457 | 3,459 |
| DSP blocks | 4 | 1 |
| Block RAM (18 Kbit) | 1, for the shadow stack | 10, for the AES tables |

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests, Sail reference | **275 / 275** |
| Random programs compared with Spike | 17,005,736 instructions, 0 differences |
| Formal proof of the PMP and Smepmp rules for data accesses and denied fetches | proved |
| Random programs against a model of the control-flow checks | 3,058,563 instructions, 0 differences |
| Cryptographic units against known and computed vectors | 11,820 vectors, 0 wrong |

Full report: [tests.md](tests.md)

## Getting Started

### Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| Verilator | 5.020 or later | Simulation |
| Python | 3.10 or later | Test-program builders |
| RISC-V GCC | 13.2 or later, `riscv-none-elf-*` or `riscv64-unknown-elf-*` | Test programs and firmware |
| Vivado | 2023.2 | FPGA builds |

`RISCV_TC=/path/to/toolchain/bin` selects a toolchain that is not on `PATH`.

### Build and test

```bash
./build.sh sim        # smoke program on the SoC
./security.sh         # User mode, Machine Mode Lockdown, control-flow integrity
./run_arch.sh         # privileged rules, atomics, control-flow integrity, crypto vectors
./run_cfi.sh          # random control-flow programs against a model
./run_debug.sh        # JTAG debugging
./run_rvfi.sh         # retirement trace
./run_tests.sh        # all of these, compared with tests/expected.txt
./build.sh clean      # remove simulation files
```

## Memory Map

| Address | Unit | Access | Use |
| :--- | :--- | :---: | :--- |
| `0x0000_0000 – 0x0000_7FFF` | Instruction memory | R | 32 KB |
| `0x1000_0000` | PRNG | R | Pseudo-random sequence for tests, 32-bit LFSR with a fixed seed |
| `0x1000_0004` | Identification | R | Constant `0x5051_0001` |
| `0x1000_0008`, `0x1000_000C` | Word mixer, reset of the mixer | R/W, W | Non-cryptographic mixing of written words |
| `0x1000_0100 – 0x1000_01DF` | Keccak-f[1600] | R/W | One permutation, 24 cycles |
| `0x1000_0200 – 0x1000_023F` | ML-KEM butterfly | R/W | `a + zeta*b` and `a - zeta*b` modulo 3329 |
| `0x1000_0300 – 0x1000_033F` | AES-128 | R/W | Encryption of one block, 11 cycles |
| `0x1000_0400 – 0x1000_047F` | SHA-256 | R/W | Hash of one 512-bit block, 64 cycles |
| `0x2000_0000` | `tohost` | W | Simulation mailbox |
| `0x8000_0000 – 0x8000_7FFF` | Data memory | R/W | 32 KB |

Registers of the units and the rules of the control-flow checks: [docs/design-notes.md](docs/design-notes.md#security-functions).

## Repository Layout

```
MIST-Q/
├── rtl/
│   ├── mist_q_soc.sv           SoC: core, memories, security block
│   ├── mist_q_pqc.sv           security block: address decoding of the units, PRNG
│   ├── mist_q_keccak32.sv      32-bit wrapper of the Keccak permutation
│   ├── mist_q_ntt32.sv         32-bit wrapper of the ML-KEM butterfly
│   ├── mist_q_aes.sv           AES-128 encryption
│   └── mist_q_sha256.sv        SHA-256 of one block
├── shared/                     MIST-ES scalar core, Keccak and butterfly units, programs
├── tb/                         testbenches
├── programs/, sw/              smoke and security test programs
├── tests/                      expected results, crypto vectors, formal proof
├── verif/                      architecture tests, comparison with Spike, control-flow model
├── fpga/arty_bench/            benchmark SoC for the Arty A7-100T
└── docs/                       design notes
```

## Documentation

- [tests.md](tests.md): test report
- [docs/design-notes.md](docs/design-notes.md): microarchitecture, PMP check, registers of the units, control-flow integrity
- [verif/README.md](verif/README.md): architecture tests and comparison with the models
- [fpga/arty_bench/README.md](fpga/arty_bench/README.md): benchmarks on the board

## License

Released under the [MIT License](LICENSE).

# Dhrystone v2.1 Evaluation Suite for MIST-Q

This document details the toolchain, compiler options, execution parameters, score calculations, and benchmark results for the **MIST-Q** post-quantum root-of-trust RISC-V (RV32IMAC) processor core running the **Dhrystone v2.1** benchmark.

---

## Benchmark Parameters

| Parameter | Value | Description |
| :--- | :--- | :--- |
| **Benchmark** | Dhrystone 2.1 | Industry-standard integer benchmark (C language) |
| **Target Architecture** | `rv32imac_zicsr` | 32-bit RISC-V with M, A, C extensions & CSRs |
| **ABI** | `ilp32` | 32-bit integer, long, pointer |
| **Number of Runs** | 1,000 | Number of iterations executed through the main test loop |
| **Compiler** | `riscv64-unknown-elf-gcc` (13.2.0) | Bare-metal cross compiler |
| **Optimization Flags** | `-O2 -ffreestanding -fno-builtin` | Standard embedded optimization flags |
| **Memory Map** | Split IMEM (0x0) / DRAM (0x8000_0000) | 64 KB IMEM, 64 KB DRAM, memory-mapped tohost |
| **Simulation Platform**| Verilator 5.020 | Cycle-accurate RTL simulation |

---

## Formulae & Calculations

1. **Dhrystones per Second:**
   $$\text{Dhrystones/sec} = \frac{\text{Number of Runs}}{\text{Execution Time (seconds)}}$$
   At a normalized clock frequency of $1\text{ MHz}$ ($1\text{ cycle} = 1\,\mu\text{s}$):
   $$\text{Dhrystones/sec/MHz} = \frac{\text{Number of Runs} \times 10^6}{\text{Total Clock Cycles}}$$

2. **DMIPS (Dhrystone MIPS):**
   $$\text{DMIPS} = \frac{\text{Dhrystones/sec}}{1757}$$
   *(1757 represents the Dhrystones/sec measured on a VAX 11/780 nominal 1 MIPS machine).*

3. **DMIPS/MHz:**
   $$\text{DMIPS/MHz} = \frac{\text{Dhrystones/sec/MHz}}{1757}$$

4. **Cycles Per Instruction (CPI):**
   $$\text{CPI} = \frac{\text{Total Cycles}}{\text{Total Instructions Executed}}$$

---

## Running the Benchmark

```bash
# Run standalone Dhrystone
cd dhrystone
./run_dhrystone.sh
```

# CoreMark Evaluation Suite for MIST-Q

This document details the toolchain, compiler options, execution parameters, score calculations, and benchmark results for the **MIST-Q** post-quantum root-of-trust RISC-V (RV32IMAC) processor core running **EEMBC CoreMark**.

---

## Benchmark Configuration

| Parameter | Value | Description |
| :--- | :--- | :--- |
| **Benchmark** | EEMBC CoreMark v1.0 | Standard embedded compute benchmark |
| **Target Architecture** | `rv32imac_zicsr` | 32-bit RISC-V with M, A, C extensions & CSRs |
| **ABI** | `ilp32` | 32-bit integer, long, pointer |
| **Iterations** | 10 (simulation) / 1,000 (standard) | Number of benchmark passes |
| **Compiler** | `riscv64-unknown-elf-gcc` (13.2.0) | Bare-metal cross compiler |
| **Optimization Flags** | `-O2 -ffreestanding -fno-builtin` | Performance compiler options |
| **Memory Model** | Static Allocation (`MEM_METHOD=MEM_STATIC`) | Pre-allocated memory arrays |
| **Timing Method** | Hardware `mcycle` CSR | Direct cycle counting via `csrr mcycle` |
| **Simulation Platform**| Verilator 5.020 | Cycle-accurate RTL simulation |

---

## Scoring Formula

$$\text{CoreMark/MHz} = \frac{1\,000\,000}{\text{Cycles per Iteration}} = \frac{1\,000\,000 \times \text{Iterations}}{\text{Total Clock Cycles}}$$

---

## Running the Benchmark

```bash
# Fast 10-iteration verification run
cd coremark
./run_coremark_10.sh

# Full 1,000-iteration benchmark run
./run_coremark_sim.sh
```

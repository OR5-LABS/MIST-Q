# MIST-Q Processor Core — Benchmark Report

Comprehensive performance evaluation and benchmark methodology for the **MIST-Q** (RV32IMAC + Zicsr) post-quantum Root-of-Trust multi-cycle processor core.

---

## Executive Summary

| Benchmark | Workload / Scale | Metric | Status |
| :--- | :--- | :--- | :---: |
| **EEMBC CoreMark** | 10 iterations (cycle-accurate) | **1.2841 CoreMark/MHz** (778,727.7 cycles/iter) | **PASS** (CRCs Validated) |
| **Dhrystone v2.1** | 1,000 runs | **0.467 DMIPS/MHz** (822 Dhrystones/sec/MHz, CPI = 2.471) | **PASS** (Self-check clean) |
| **Post-Quantum Crypto** | Keccak-f[1600] Permutation | Memory-mapped 25-lane 1600-bit state accelerator | **PASS** (Smoke & Verification) |
| **Lattice Cryptography** | Kyber (ML-KEM) NTT | Modulo 3329 butterfly accelerator engine | **PASS** (Smoke & Verification) |
| **Symmetric Crypto** | AES-128 (FIPS-197) | 12-cycle constant-time block cipher | **PASS** (Smoke & Verification) |
| **Hash Accelerator** | SHA-256 (FIPS-180-4) | 65-cycle constant-time compression engine | **PASS** (Smoke & Verification) |
| **Entropy Source** | Hardware TRNG | 32-bit Galois LFSR (polynomial `0x8000_0057`) | **PASS** (Verified @ `0x1000_0000`) |

All benchmarks are compiled with the standard embedded toolchain:
```bash
riscv64-unknown-elf-gcc -O2 -march=rv32imac_zicsr -mabi=ilp32
```
All numbers are measured in cycle-accurate **Verilator 5.020** RTL simulation using the exact synthesizable core and memory model.

---

## 1. EEMBC CoreMark

CoreMark measures core pipeline and FSM control efficiency, memory access sequencing, integer ALU speed, and compiler code generation quality through three synthetic workloads: linked-list manipulation, matrix multiplication, and state-machine execution.

### Environment & Compilation
- **Workload:** EEMBC CoreMark v1.0
- **Compiler:** `riscv64-unknown-elf-gcc (GCC 13.2.0)`
- **Optimization:** `-O2 -march=rv32imac_zicsr -mabi=ilp32`
- **Memory Allocation:** Static allocation (`MEM_METHOD=MEM_STATIC`), Harvard-mapped RAM (`bench.ld`)
- **Simulation Harness:** Cycle-accurate Verilator driver (`bench/verilator/main.cpp`)

### Simulation Results (10 Iterations)

```text
2K performance run parameters for coremark.
CoreMark Size    : 666
Total ticks      : 7787277
Total time (secs): 7787277
Iterations       : 10
Compiler version : riscv64-unknown-elf-gcc
Compiler flags   : -march=rv32imac_zicsr -mabi=ilp32 -O2
Memory location  : STATIC
seedcrc          : 0xe9f5
[0]crclist       : 0xe714
[0]crcmatrix     : 0x1fd7
[0]crcstate      : 0x8e3a
[0]crcfinal      : 0xfcaf
Correct operation validated. See README.md for run and reporting rules.
[BENCH] coremark                  sim_cycles=7855885       bench_cycles=7787277       PASS
[BENCH] CoreMark / MHz: 128.4146
```

### Metrics Summary

| Parameter | Value | Analysis |
| :--- | :--- | :--- |
| **Iterations** | 10 | Standard rapid cycle-accurate simulation window |
| **Total Benchmark Cycles** | 7,787,277 | Cycles spent inside timed benchmark loop |
| **Cycles / Iteration** | 778,727.7 | Steady-state execution speed per CoreMark iteration |
| **CoreMark / MHz** | **1.2841** | 1,000,000 / (Cycles per iteration) |
| **Validation Status** | **PASS** | Validated against golden CRCs (`0xe9f5`, `0xfcaf`) |

---

## 2. Dhrystone v2.1

Dhrystone evaluates integer computing performance, procedure call overhead, string manipulation, and control flow branching.

### Environment & Compilation
- **Workload:** Dhrystone Benchmark Version 2.1 (C)
- **Compiler:** `riscv64-unknown-elf-gcc (GCC 13.2.0)`
- **Optimization:** `-O2 -march=rv32imac_zicsr -mabi=ilp32 -std=gnu99`
- **Runs:** 1,000 through the benchmark loop
- **Timer / Counter:** Hardware CSRs (`mcycle`, `minstret`)

### Simulation Results (1,000 Runs)

```text
Dhrystone Benchmark, Version 2.1 (Language: C)
Program compiled without 'register' attribute

Please give the number of runs through the benchmark: 
Execution starts, 1000 runs through Dhrystone
Execution ends

Final values of the variables used in the benchmark:
Int_Glob:            5  (should be: 5)
Bool_Glob:           1  (should be: 1)
Ch_1_Glob:           A  (should be: A)
Ch_2_Glob:           B  (should be: B)
Arr_1_Glob[8]:       7  (should be: 7)
Arr_2_Glob[8][7]:    1010  (should be: Number_Of_Runs + 10)

Number_Of_Runs: 1000
User_Time: 1216067 cycles, 492029 insn
Cycles_Per_Instruction: 2.471
Dhrystones_Per_Second_Per_MHz: 822
DMIPS_Per_MHz: 0.467
[BENCH] dhrystone                 sim_cycles=1360592       PASS
```

### Metrics Summary

| Parameter | Value | Analysis |
| :--- | :--- | :--- |
| **Number of Runs** | 1,000 | Standard benchmark workload |
| **Benchmark Cycles** | 1,216,067 | Cycles spent in timed execution |
| **Retired Instructions** | 492,029 | Instructions retired in timed window |
| **Cycles Per Instruction (CPI)** | **2.471** | Exceptional for a non-pipelined multi-cycle core |
| **Dhrystones / Sec / MHz** | **822** | Unscaled Dhrystone score |
| **DMIPS / MHz** | **0.467** | VAX 11/780 normalized (822 / 1757) |

---

## 3. How to Reproduce Benchmarks

All benchmark targets are fully automated:

```bash
# Compile and run full benchmark suite and print markdown report:
make -C bench all

# Run individual benchmarks:
make -C bench run-mist_q-coremark
make -C bench run-mist_q-dhrystone

# Or use root shortcuts:
make coremark
make dhrystone
```

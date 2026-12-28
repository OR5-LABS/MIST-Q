# Verification and test report: MIST-Q

MIST-Q combines the MIST-ES core (RV32IMACB with Zicsr, Zifencei, Zicntr, Zbc, Zcb, Zicond, Zkne and
SHA-256 instructions, Machine and User mode, 8 PMP regions with Smepmp, control-flow integrity) with
units for Keccak-f[1600], the ML-KEM butterfly, AES-128 and SHA-256. All results below belong to RTL
commit `ea58e55`. Simulator: Verilator 5.036.

## 1. Summary

The core in MIST-Q is always built with `SECURE=1`. The same source with `SECURE=0` was also tested.

| Method | MIST-Q (`SECURE=1`) | `SECURE=0` |
| :--- | :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1 reference) | **275 / 275** | **194 / 194** |
| Random programs compared with Spike | 4,334,377 instructions, 0 differences | 2,000,000 instructions, 0 differences |
| The same with random memory wait states | 4,334,877 instructions, 0 differences | 2,000,000 instructions, 0 differences |
| The same with wait states and single-bit errors in the register file | 4,336,482 instructions, 0 differences | – |
| Random calls, returns and indirect jumps compared with a model of the control-flow checks | 3,058,563 instructions, 0 differences | – |
| Upstream `riscv-tests` (`d11abcf`) | 109 / 110 | 108 / 110 |
| Formal proof of the PMP access rules | proved, 8 regions | – |
| Crypto units, known and random vectors | 11,820 vectors, 0 wrong | |
| Planted bugs found | 28 of 28 | |

## 2. Repository regression

`./run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`. All 6 scripts pass.

| Script | What it checks | PASS lines |
| :--- | :--- | :---: |
| `build.sh` | Smoke program on the SoC: one or two known vectors on every crypto unit, PRNG, equal cycle counts for different inputs | 1 |
| `run_arch.sh` | Privileged rules, atomics, control-flow integrity with interrupts, all crypto vectors (tables below) | 4 |
| `run_cfi.sh` | 24 random programs with right and wrong calls, returns and indirect jumps, against a model (section 5) | 1 |
| `run_debug.sh` | JTAG debugging: halt, resume, register, CSR and memory access; a single step ends at the trap handler if the instruction traps, and takes no pending interrupt; `dcsr.prv` | 2 |
| `run_rvfi.sh` | Consistency of the retirement trace | 2 |
| `security.sh` | User mode cannot access Machine CSRs or execute `MRET`; Machine Mode Lockdown; control-flow integrity | 6 |

`sw/arch_test.S`, on the core with `SECURE=0` (checks 0 to 9 and 23) and `SECURE=1` (all):

| Check | Rule |
| :---: | :--- |
| 0, 9 | Accesses to CSRs that do not exist, writes to read-only CSRs and reserved encodings trap |
| 1, 2, 3 | `mie`, `mepc` and `mtvec` keep implemented bits only; `mcycle` is writable |
| 4 | An instruction that traps does not count in `minstret` |
| 5, 6 | An interrupt enabled by a CSR write or by `MRET` is taken before the next instruction |
| 7 | A software interrupt comes before a timer interrupt |
| 8 | `WFI` and compressed HINT encodings are legal |
| 10, 11, 13 | A load, store or instruction over two words faults if only the second word is denied; `mtval` is that word; nothing is written |
| 12 | An illegal load format traps as illegal, whatever its address |
| 14 | A divide that traps does not disturb a multiply in the handler |
| 15, 16, 17 | `pmpcfg` keeps legal values only; a locked TOR rule locks the address below it; regions 8 to 15 read zero |
| 18, 19, 20 | In User mode: interrupts are enabled whatever `mstatus.MIE` says, `mstatus.TW` applies, counters are not readable |
| 21 | `LR`, `SC` and the other atomics fault on a word that is denied, or read-only for those that write |
| 22 | Misaligned atomics trap |
| 24 | A new PMP rule applies to the instruction directly after the CSR write |
| 25 | The time of the trap for a denied instruction word does not depend on the bits of the word |
| 23 | `SC` succeeds once after `LR`, and fails after a store or a trap |

`sw/cfi_irq_test.S` enables control-flow integrity and checks that calls and returns in every form are
accepted, also with nested calls and with an interrupt handler that makes calls; that a return address
changed on the stack is caught; and that an interrupt between an indirect jump and its target does not
hide a missing landing pad (40 different moments).

## 3. RISC-V architecture tests

Every test compares its results with values computed by the Sail RISC-V model.

| Group | `SECURE=1` | `SECURE=0` |
| :--- | :---: | :---: |
| I | 39 / 39 | 39 / 39 |
| M, Zmmul | 12 / 12 | 12 / 12 |
| Zaamo, Zalrsc | 11 / 11 | 11 / 11 |
| Zca, Zcb | 37 / 37 | 37 / 37 |
| Zba, Zbb, Zbc, Zbs | 34 / 34 | 34 / 34 |
| Zicond | 2 / 2 | 2 / 2 |
| Zkne | 2 / 2 | 2 / 2 |
| Zicsr, Zicntr, Zifencei | 9 / 9 | 9 / 9 |
| Exceptions | 8 / 8 | 7 / 7 |
| Interrupts | 22 / 22 | 12 / 12 |
| Machine-mode CSRs and trap return (Sm) | 29 / 29 | 29 / 29 |
| User mode | 9 / 9 | – |
| PMP | 61 / 61 | – |
| **Total** | **275 / 275** | **194 / 194** |

## 4. Comparison with Spike

Random programs run at the same time on the RTL and on Spike, the RISC-V reference simulator. After
every instruction the bench compares the address, the register result, the memory writes and the trap
state, including all PMP registers. The programs contain atomics, bit manipulation, AES and SHA-256
instructions, compressed code, misaligned accesses, User mode, PMP changes, and interrupts at random moments.

| Run | Instructions | In User mode | Traps | Interrupts | Differences |
| :--- | ---: | ---: | ---: | ---: | :---: |
| `SECURE=1` | 4,334,377 | 161,110 | 185,478 | 277,180 | 0 |
| `SECURE=1`, random wait states | 4,334,877 | 159,410 | 184,856 | 283,947 | 0 |
| `SECURE=1`, wait states and register errors | 4,336,482 | 158,163 | 183,888 | 292,193 | 0 |
| `SECURE=0` | 2,000,000 | – | 43,977 | 144,964 | 0 |
| `SECURE=0`, random wait states | 2,000,000 | – | 43,598 | 149,966 | 0 |

In the run with register errors the bench changes one bit of a stored code word every 13 cycles on average, or restores it. The core corrected
its operands and repeated an instruction 3,453,610 times.

The bench accepts behaviour that the specification leaves open and counts each case; the counts are in the log.
Control-flow integrity was off in these runs, because Spike does not have it.

## 5. Control-flow integrity against a model

`verif/cfi/gen.py` writes random programs with calls, returns and indirect jumps in every form: right ones, forged and shifted return addresses, returns without a
call, missing landing pads, traps at a landing pad, up to 70 nested calls. `verif/cfi/tb_cfi.sv` contains a model of the rules in the README, written without the RTL. It
follows the retirement trace and says for every instruction whether it must trap with cause 18, with which `mtval`, and where it goes. Interrupts come at random moments; half of
the programs run with wait states and register errors. A forged return can damage a program's own bookkeeping; the bench then ends it after 100,000 instructions.

| | |
| :--- | ---: |
| Programs | 400 |
| Programs in which the checks were on at the end | 396 |
| Instructions | 3,058,563 |
| Calls completed | 164,152 |
| Returns completed | 171,228 |
| Indirect jumps completed | 129,685 |
| Refused: missing landing pad | 4,901 |
| Refused: wrong return address | 22,236 |
| Calls on a full shadow stack | 24,288 |
| Returns on an empty shadow stack | 55,373 |
| Interrupts | 95,056 |
| Cycles an interrupt waited for a landing pad | 1,824 |
| Differences | 0 |

## 6. Formal proof of the PMP access rules

`tests/formal/pmp_access.sh` proves with k-induction, for 8 regions and for any program, any rules, any
`mseccfg`, any interrupts, wait states and debugger actions:

- an access fault is reported exactly when the rules deny a word of the access, with the right cause;
- a denied fetch, load, store or atomic makes no access on the data bus;
- an instruction that traps writes no register, and a denied one changes no CSR and does not choose the next instruction address;
- the decision used for an access is the one about its own address and the current rules, although comparison and decision are in different cycles;
- the time from a denied fetch to its trap does not depend on the bits of the denied word.

The instruction memory is read while a fetch address is checked, as in the earlier version; the proof shows that the word has no effect. The data bus has no access
before the decision.

The rules in the proof are written separately from the RTL. The product of the multiplier is replaced
by an arbitrary value, because no property depends on it.

## 7. Crypto units

`tests/crypto/tb_crypto.sv` drives the register interface of every unit and compares with
`tests/crypto/vectors.txt`, which `tests/crypto/gen.py` creates. It also checks that a unit needs the
same number of cycles for every input.


| Unit | Vectors | Reference | Cycles |
| :--- | ---: | :--- | :---: |
| AES-128 encryption | 1,005 | FIPS 197 and SP 800-38A examples; random blocks from OpenSSL | 11 |
| SHA-256, one block | 449 | Messages of 0 to 55 bytes, hashlib | 64 |
| Keccak-f[1600] | 182 | Every permutation of 75 SHA3-256, SHA3-512 and SHAKE128 hashes, checked against hashlib | 24 |
| ML-KEM butterfly | 10,184 | All 128 constants of FIPS 203, corner cases, random values | 2 |

Equal cycle counts say nothing about power or electromagnetic side channels; these were not measured.

## 8. Upstream riscv-tests

`rv32ui`, `rv32um`, `rv32ua`, `rv32uc`, `rv32mi`, `rv32uzba`, `rv32uzbb`, `rv32uzbc` and `rv32uzbs`: 109 / 110 pass with
`SECURE=1`, 108 / 110 with `SECURE=0`.

| Test | Reason |
| :--- | :--- |
| `rv32mi/breakpoint` | Tests trigger registers, which this core does not have |
| `rv32mi/pmpaddr` | Tests PMP, which `SECURE=0` does not have |

## 9. Planted bugs

28 bugs were planted, one at a time, in the parts that are new or changed:

| Planted bug | Found by |
| :--- | :--- |
| CSR instruction goes directly to the next fetch: PMP masks one cycle old | `arch_test.S` |
| TOR region without its lower bound | Spike, `arch_test.S` |
| Decision about the first word of a straddling fetch overwritten during a wait state | Spike |
| SC writes before the PMP decision counts | Spike |
| Atomics need only read permission | Spike, `arch_test.S` |
| First word of a misaligned access before the decision about the second | Spike, `arch_test.S` |
| Fetch decision taken again after an ECC correction | Spike |
| Misaligned atomic judged on an uncorrected address | Spike |
| Return accepted with an empty shadow stack | `run_cfi.sh` |
| Interrupt taken before the landing pad is checked | `run_cfi.sh`, `cfi_irq_test.S` |
| Call on a full shadow stack moves the pointer | `run_cfi.sh` |
| Landing pad still expected after a trap | `run_cfi.sh`, `cfi_irq_test.S` |
| CLMULH equals CLMULR | Spike |
| MINU and MAXU compare signed | Spike |
| Reserved unary encoding accepted | Spike |
| C.LH and C.LHU exchanged | Spike |
| `mtval` of a denied second word is the first address | Spike, `arch_test.S` |
| Return target loses bit 1 | `run_cfi.sh`, `cfi_irq_test.S` |
| CFIE can be cleared | `cfi_irq_test.S` |
| MML: Machine mode executes outside all regions | Spike |
| Locked rule does not bind Machine mode | Spike, `arch_test.S` |
| Butterfly: reduction constant one too small | crypto vectors |
| SHA-256: round constant one round late | crypto vectors |
| Keccak: a write changes both halves of a lane | crypto vectors |
| `aes32esmi`: product with 2 without the reduction | Spike |
| Time of the trap depends on a denied word | `arch_test.S` |
| Return check without the upper half of the address | `run_cfi.sh` |
| Load of a denied address reaches the bus | Spike, `run_cfi.sh` |

## 10. Benchmarks on the board

Digilent Arty A7-100T, 100 MHz, code and data in block RAM, all security functions built in. Each run is timed by the cycle counter of
the SoC and by the PC that receives the report.

| | CoreMark | Dhrystone 2.1 |
| :--- | :---: | :---: |
| Score | **164.6 CoreMark**, 1.646 per MHz | **63.9 DMIPS**, 0.639 per MHz |
| Iterations | 5,000 | 500,000 |
| Cycles | 3,036,971,154 | 445,000,042 |
| Time from the cycle counter | 30.37 s | 4.45 s |
| Time measured by the PC | 30.38 s | 4.46 s |
| Result check | Checksums correct | Correct |

A third program uses the crypto units on the board and compares the results with published vectors or with software:

| Check | Result | Clock cycles, register accesses included |
| :--- | :---: | ---: |
| AES-128, examples of FIPS 197 and SP 800-38A | 2 / 2 | 243 for a block |
| SHA-256 of "abc" and of an empty message | 2 / 2 | 525 for a block |
| SHA3-256 of "abc" and of an empty message | 2 / 2 | 1,567 for a block |
| ML-KEM NTT, 896 butterflies, against software | 1 / 1 | 33,653 |

Logs: [fpga/arty_bench/results/](fpga/arty_bench/results/).

## 11. Reproducing the results

```bash
./run_tests.sh                          # section 2, needs Verilator and a RISC-V GCC
SEEDS=400 FIRST=1000 ./run_cfi.sh       # section 5
tests/formal/pmp_access.sh <work dir>   # section 6, needs yosys with slang and Boolector
```

Architecture tests and the comparison with Spike: [verif/README.md](verif/README.md).

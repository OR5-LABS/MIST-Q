# MIST-Q test report

All results belong to RTL commit `ea58e55`; later commits change tests, documents and comments.

MIST-Q builds the scalar core with `SECURE=1` (User mode, PMP, control-flow integrity, register file with error correction). The same source with `SECURE=0` was
tested too.

## 1. Summary

| Test | What it checks | Amount | Result | Section |
| :--- | :--- | :--- | :--- | :---: |
| Repository regression | SoC, privilege, control flow, crypto units, debug, trace | 6 scripts | 6 / 6 | 2 |
| RISC-V architecture tests, `SECURE=1` | ISA, traps, interrupts, User mode, PMP | 275 tests | **275 / 275** | 4 |
| RISC-V architecture tests, `SECURE=0` | ISA, traps, interrupts | 194 tests | **194 / 194** | 4 |
| Random programs against Spike | Every instruction, trap, interrupt and PMP register | 17,005,736 instructions | 0 differences | 5 |
| Upstream `riscv-tests` | ISA and machine mode | 110 tests | 109 / 110; `SECURE=0` 108 / 110 | 6 |
| Formal proof of the PMP access rules | Every access of any program | Unbounded, 8 regions | proved | 7 |
| Random control-flow programs against a model | Calls, returns, indirect jumps | 3,058,563 instructions | 0 differences | 8 |
| Cryptographic units | Known and computed vectors, cycle counts | 11,820 vectors | 0 wrong | 9 |
| Check of all instruction codes | Legal codes run, others trap | Every 16-bit and 32-bit code | no difference | 10 |
| Planted bugs | Quality of the tests | 28 bugs | 28 found | 11 |
| CoreMark, Dhrystone, crypto program | Speed and results on the board, 100 MHz | 30.4 s, 4.5 s, 7 checks | 1.646 CoreMark/MHz, 0.639 DMIPS/MHz, 7 / 7 | 12 |

Tools: Verilator 5.036, Spike `7d673bd`, `riscv-arch-test` `ff048d2` with the Sail RISC-V model 0.17.1, `riscv-tests` `d11abcf`, yosys with slang and Boolector,
GCC 14.2.0 (architecture tests: GCC 15.2.0), Vivado 2023.2.

## 2. Repository regression

`./run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with `tests/expected.txt`.

| Script | Design | What it checks | PASS lines | Result |
| :--- | :--- | :--- | :---: | :---: |
| `build.sh` | SoC | Smoke program: one or two known vectors on every crypto unit, PRNG, equal cycle counts for two inputs of AES and SHA-256 | 1 | pass |
| `run_arch.sh` | Core with CLINT, `SECURE` 0 and 1; crypto units | Privileged rules, atomics, control-flow integrity with interrupts, all crypto vectors | 4 | pass |
| `run_cfi.sh` | Core | 24 random programs with right and wrong calls, returns and indirect jumps, against a model | 1 | pass |
| `run_debug.sh` | Core with JTAG module | Halt, resume, register, CSR and memory access; a single step ends at the trap handler if the instruction traps, and takes no pending interrupt; `dcsr.prv` | 2 | pass |
| `run_rvfi.sh` | SoC | Consistency of the retirement trace | 2 | pass |
| `security.sh` | SoC | Three programs: User mode, Machine Mode Lockdown, control-flow integrity | 6 | pass |

`run_debug.sh` and `run_rvfi.sh` print a heading that contains the word PASS, which counts as one of their two lines; `security.sh` prints two lines for each program.
`./run_debug.sh neg` and `./run_rvfi.sh neg` are negative controls.

## 3. Directed tests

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

| Program | Covers |
| :--- | :--- |
| `sw/upriv_test.S` | Reads and writes of Machine CSRs and `MRET` in User mode trap with cause 2; `mscratch` keeps its value |
| `sw/mml_test.S` | Machine Mode Lockdown: rules for User mode only, execution outside all rules, new executable rules, `RLB` with a locked rule |
| `sw/cfi_test.S` | Checks off: an indirect jump runs; checks on: missing landing pad and forged return address raise cause 18 |

## 4. RISC-V architecture tests

`riscv-arch-test` commit `ff048d2`. Every test compares its results with values computed by the Sail model.

| Group | `SECURE=1` | `SECURE=0` |
| :--- | :---: | :---: |
| I | 39 / 39 | 39 / 39 |
| M | 8 / 8 | 8 / 8 |
| Zmmul | 4 / 4 | 4 / 4 |
| Zaamo | 9 / 9 | 9 / 9 |
| Zalrsc | 2 / 2 | 2 / 2 |
| Zca | 26 / 26 | 26 / 26 |
| Zcb | 11 / 11 | 11 / 11 |
| Zba | 3 / 3 | 3 / 3 |
| Zbb | 18 / 18 | 18 / 18 |
| Zbc | 3 / 3 | 3 / 3 |
| Zbkc | 2 / 2 | 2 / 2 |
| Zbs | 8 / 8 | 8 / 8 |
| Zicond | 2 / 2 | 2 / 2 |
| Zkne | 2 / 2 | 2 / 2 |
| Zicsr | 6 / 6 | 6 / 6 |
| Zicntr | 2 / 2 | 2 / 2 |
| Zifencei | 1 / 1 | 1 / 1 |
| Exceptions | 8 / 8 | 7 / 7 |
| Interrupts | 22 / 22 | 12 / 12 |
| Machine-mode CSRs and trap return (Sm) | 29 / 29 | 29 / 29 |
| User mode | 9 / 9 | – |
| PMP | 61 / 61 | – |
| **Total** | **275 / 275** | **194 / 194** |

## 5. Random programs against Spike

Random programs run at the same time on the core and on Spike. After every instruction the bench compares the `pc`, the register result, the
memory writes and the trap state, including all PMP registers.

- **Generator** (`verif/spike/gen.h`): arithmetic, multiply and divide, atomics, LR/SC pairs, bit manipulation, AES and SHA-256 instructions, compressed code, branches, loops, calls,
  self-modifying code, misaligned accesses, CSR accesses, `MRET`, illegal codes, User-mode sections, `MPRV`, `TW`, PMP and Smepmp rules that change directly before an access.
- **Interrupts:** timer, software and external lines change at random moments.
- **Register errors:** one bit of a stored code word changes every 13 cycles on average, or is restored. The core corrected its operands and repeated an instruction
  3,453,610 times.
- **Control-flow integrity** was off in these runs; section 8 tests it.

| Run | Programs | Instructions | In User mode | Traps | Interrupts | Differences |
| :--- | ---: | ---: | ---: | ---: | ---: | :---: |
| `SECURE=1` | 500 | 4,334,377 | 161,110 | 185,478 | 277,180 | **0** |
| `SECURE=1`, random wait states | 500 | 4,334,877 | 159,410 | 184,856 | 283,947 | **0** |
| `SECURE=1`, wait states and register errors | 500 | 4,336,482 | 158,163 | 183,888 | 292,193 | **0** |
| `SECURE=0` | 200 | 2,000,000 | – | 43,977 | 144,964 | **0** |
| `SECURE=0`, random wait states | 200 | 2,000,000 | – | 43,598 | 149,966 | **0** |

Seeds 10000 to 10499 for `SECURE=1`, 20000 to 20199 for `SECURE=0`. Differences that the specification allows are accepted and counted (all five runs):

| Accepted | Count |
| :--- | ---: |
| Misaligned `LR`, `SC` or atomic: misaligned exception instead of an access fault | 28,307 |
| Misaligned access over two PMP rules: each word is allowed, the core splits the access | 20,977 |
| Misaligned access, second word denied: `mtval` is the address of that word | 8,468 |
| `SC` fails after another store, atomic, trap or return since the `LR` | 6,130 |
| `mtval` = 0 for an illegal instruction | 7,987 |
| `mcycle` counts clock cycles | 4,112 |
| `mtvec.MODE`: direct mode | 950 |
| `marchid` is chosen by the implementation | 782 |
| `mip` shows the interrupt lines | 420 |

## 6. Upstream riscv-tests

Commit `d11abcf`: `rv32ui`, `rv32um`, `rv32ua`, `rv32uc`, `rv32mi`, `rv32uzba`, `rv32uzbb`, `rv32uzbc` and `rv32uzbs`.

| Configuration | Passed |
| :--- | :---: |
| `SECURE=1` | 109 / 110 |
| `SECURE=0` | 108 / 110 |

| Test | Configuration | Reason |
| :--- | :--- | :--- |
| `rv32mi/breakpoint` | both | Tests trigger registers |
| `rv32mi/pmpaddr` | `SECURE=0` | Tests PMP, a part of `SECURE=1` |

## 7. Formal proof of the PMP access rules

| | |
| :--- | :--- |
| Method | k-induction, k = 3, base case 5 steps; the result holds for any number of cycles |
| Tools | yosys with the slang frontend, yosys-smtbmc, Boolector |
| Configuration | `SECURE=1`, 8 regions |
| Result | **proved** |
| Reachability | 11 of 11 kinds of fault and access reached, with one region |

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

## 8. Random control-flow programs against a model

`verif/cfi/gen.py` writes random programs with calls, returns and indirect jumps in every form: right ones, forged and shifted return addresses, returns without a
call, missing landing pads, traps at a landing pad, up to 70 nested calls. `verif/cfi/tb_cfi.sv` contains a model of the rules in [docs/design-notes.md](docs/design-notes.md#control-flow-integrity), written without the RTL. It
follows the retirement trace and says for every instruction whether it must trap with cause 18, with which `mtval`, and where it goes. Interrupts come at random moments; half of
the programs run with wait states and register errors. A forged return can damage a program's own bookkeeping; the bench then ends it after 100,000 instructions.

| | Count |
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

## 9. Cryptographic units

`tests/crypto/tb_crypto.sv` drives the register interface of every unit and compares with `tests/crypto/vectors.txt`, which `tests/crypto/gen.py` creates. It also checks
that a unit needs the same number of cycles for every input.

| Unit | Vectors | Reference | Cycles | Wrong |
| :--- | ---: | :--- | :---: | :---: |
| AES-128 encryption | 1,005 | 5 examples of FIPS 197 and SP 800-38A; 1,000 random blocks with 20 keys, OpenSSL | 11 | 0 |
| SHA-256, one block | 449 | Messages of 0 to 55 bytes, hashlib | 64 | 0 |
| Keccak-f[1600] | 182 | Every permutation of 75 SHA3-256, SHA3-512 and SHAKE128 hashes, checked against hashlib | 24 | 0 |
| ML-KEM butterfly | 10,184 | Computed by `gen.py`: corner cases, all 128 constants of FIPS 203, random values | 2 | 0 |
| **Total** | **11,820** | | | **0** |

## 10. Check of all instruction codes

Every 16-bit code and every 32-bit code (2^30) goes through the decode logic of the core, commit `af220ed`, `SECURE=1`; the SYSTEM opcode also in User mode, with `mstatus.TW` = 0 and 1. The
illegal-instruction signal is compared with a reference made from `riscv-opcodes`: RV32IMACB with Zicsr, Zifencei, Zbc, Zcb, Zicond, Zkne and the SHA-256 instructions. The reference itself was compared
with Spike for every code.

| Codes | Legal codes that trap | Other codes that run |
| :--- | :---: | :---: |
| All 16-bit codes | 0 | 0 |
| All 32-bit codes | 0 | 65,536: `pack` 31,744, `packh` 32,768, `brev8` 1,024 |

These three instructions of Zbkb belong to the ISA of MIST-Q.

## 11. Planted bugs

28 bugs were planted, one at a time, in the RTL. Each one was run against the Spike comparison with wait states and register errors, 12 control-flow programs, the crypto vectors and
the directed programs. All 28 were found:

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

## 12. Programs on the board

Digilent Arty A7-100T, 100 MHz, code and data in block RAM, all security functions built in. The cycle counter of the SoC times each run; a PC records when
each line of the report arrives.

| | CoreMark 1.0 | Dhrystone 2.1 |
| :--- | :---: | :---: |
| Iterations | 5,000 | 500,000 |
| Clock cycles | 3,036,971,154 | 445,000,042 |
| Time from the cycle counter | 30.37 s | 4.45 s |
| Time measured by the PC | 30.38 s | 4.46 s |
| Score | 164.6 CoreMark | 63.9 DMIPS |
| Score per MHz | **1.646** | **0.639** |
| Result check | Checksums correct, "Correct operation validated" | "Correct operation validated" |

Compiler options: `-march=rv32im_zicsr -O3`.

A third program uses the crypto units and compares the results with published vectors or with software:

| Check | Correct | Clock cycles, register accesses included |
| :--- | :---: | ---: |
| AES-128, examples of FIPS 197 and SP 800-38A | 2 / 2 | 243 for a block |
| SHA-256 of "abc" and of an empty message | 2 / 2 | 525 for a block |
| SHA3-256 of "abc" and of an empty message | 2 / 2 | 1,567 for a block |
| ML-KEM NTT, 896 butterflies, against software | 1 / 1 | 33,653 |

## 13. FPGA implementation

Vivado 2023.2, `xc7a100tcsg324-1`, benchmark SoC, after place and route: 100 MHz, setup slack +0.193 ns, hold slack +0.038 ns.

| Part | LUTs | Registers | DSP blocks | Block RAM (18 Kbit) |
| :--- | ---: | ---: | :---: | :---: |
| **Core** | **5,149** | **1,457** | 4 | 1 |
| **Security block** | **5,346** | **3,459** | 1 | 10 |
| – Keccak-f[1600] | 3,473 | 1,606 | – | – |
| – SHA-256 | 903 | 1,065 | – | – |
| – AES-128 | 828 | 645 | – | 10 |
| – ML-KEM butterfly | 134 | 79 | 1 | – |
| Whole SoC with 64 KB program and 32 KB data memory | 10,556 | 5,090 | 5 | 11, and 24 of 36 Kbit |

## 14. Tool versions

| Round | Verilator | GCC | Tests | Result |
| :--- | :--- | :--- | :--- | :---: |
| Main round | 5.036 | 14.2.0 | All of this report | see section 1 |
| GitHub Actions on `af220ed`, Ubuntu 24.04 | 5.020 | 13.2 | Repository regression | 6 / 6 |

## 15. Errors found and fixed

| Error | Covered by | Fixed in |
| :--- | :--- | :--- |
| Atomics were made without a PMP check | `arch_test.S` 21, Spike, proof | `5063d38` |
| The second word of a fetch, load or store was not checked | `arch_test.S` 10, 11, 13, Spike, proof | `5063d38` |
| A locked TOR rule did not lock the address below it; `pmpcfg` kept illegal values | `arch_test.S` 15 to 17 | `5063d38` |
| An interrupt between an indirect jump and its target hid a missing landing pad | `cfi_irq_test.S`, `run_cfi.sh` | `5063d38` |
| An interrupt enabled by a CSR write or `MRET` was taken late; wrong order of software and timer interrupt | `arch_test.S` 5 to 7 | `5063d38` |
| Access to unknown CSRs; `minstret` counted traps; User mode read the counters | `arch_test.S` 0, 4, 20 | `5063d38` |
| Misaligned atomics and reserved encodings were executed; `WFI` and HINTs trapped | `arch_test.S` 0, 8, 9, 22 | `5063d38` |
| The decision about the first word of a fetch over two words was lost in a wait state | Proof, Spike | `e00b014` |

## 16. Reproducing the results

```bash
./run_tests.sh                          # section 2: Verilator, Python and a RISC-V GCC
SEEDS=400 FIRST=1000 ./run_cfi.sh       # section 8
tests/formal/pmp_access.sh <work dir>   # section 7: yosys with slang and Boolector
fpga/arty_bench/bench.sh                # section 12: Vivado and the board; -b dhrystone, -b crypto
```

Sections 4 and 5: [verif/README.md](verif/README.md).

# MIST-Q

**SoC with memory protection, control-flow integrity and cryptographic units**. Part of the OR5 Labs OR5 core family.

[![CI](https://github.com/OR5-LABS/MIST-Q/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/MIST-Q/actions/workflows/ci.yml)

Test methods and results are in [tests.md](../tests.md).

## Purpose

The family's security SoC: MIST-ES in its SECURE configuration plus memory-mapped crypto units.

| | |
|---|---|
| ISA | RV32IMACB with Zbc, Zcb, Zicond, Zkne and SHA-256 instructions (MIST-ES core, SECURE build) |
| Specialty | Memory protection, control-flow integrity, and units for Keccak and the ML-KEM butterfly. |
| License | MIT |

## Microarchitecture

`shared/mist_es/rtl/mist_es_core.sv` executes one instruction at a time. Every step starts and ends in registers. Memories are synchronous:
address in one cycle, data in the next; `mem_stall` adds wait states. Parameters select the configuration: MIST-Q sets `SECURE`, `XB` (bit manipulation),
`ZK` (scalar crypto) and `CFI`.

| Instruction | Clock cycles |
| :--- | :---: |
| ALU, branch, jump | 2 |
| CSR access, bit manipulation, AES, SHA-256, `CZERO` | 3 |
| Store / misaligned over two words | 3 / 5 |
| Load / misaligned over two words | 4 / 6 |
| Multiply / divide | 4 / 37 to 38 |
| `LR` / `SC` / other atomics | 4 / 3 / 6 |
| Return with control-flow checks on | 4 |

A 32-bit instruction at an odd halfword takes one more cycle.

### PMP check

`mist_es_pmp.sv` works in two steps. The cycle that has the address compares it with all regions and ends in registers; the next cycle decides.

| Access | Compared in | Decided in |
| :--- | :--- | :--- |
| Fetch | fetch cycle | execute cycle: a denied instruction only traps |
| Load, store, atomic | execute cycle | the cycle that makes the access, if it is allowed |
| Second word of a misaligned load or store | the cycle after | before the access to the first word |

- The instruction memory is read while the fetch address is checked, as in the earlier version. The word of a denied fetch has no effect: it
  does not choose the next address, is not shown in the trace, and does not change the time of the trap.
- The size masks of the NAPOT regions are in registers. The instruction after a CSR access is fetched one cycle later, so that they are up to date.

### Register file

The operand registers take the stored code words. The execute cycle uses their data bits and detects an error; then the instruction has no effect,
the operands are corrected, and the cycle is repeated.

### Security block

`rtl/mist_q_pqc.sv`: Keccak-f[1600], ML-KEM butterfly, AES-128 encryption, SHA-256 of one block, pseudo-random generator, capability register. A result of the
butterfly is ready at the third clock edge after the write of an operand. The core needs at least three cycles from a store to the read of the next load; an
assertion in simulation checks it for other bus masters.

## Security functions

- ML-KEM: the hardware computes one butterfly of the forward transform at a time, and the Keccak permutation. Software does the rest of the algorithm.
- The pseudo-random register is a 32-bit LFSR with a fixed seed, for tests. Keys need an external random source.
- AES encrypts. The SHA-256 unit starts from the initial value every time and hashes messages of one block.
- The register file corrects single-bit errors.
- The shadow stack holds 64 return addresses and follows one thread of execution, in both privilege modes.
- The cycle counts of the crypto units are the same for every input.

### Registers of the units

All registers are 32 bits wide. `ctrl` bit 0 starts a unit; `status` bit 0 is 1 while it works.

| Unit | Address | Access | Register |
| :--- | :--- | :---: | :--- |
| PRNG | `0x1000_0000` | R | Pseudo-random word (Galois LFSR); a read moves to the next one |
| Word mixer | `0x1000_0008` | R/W | A write mixes the word into a 32-bit value |
| | `0x1000_000C` | W | Sets the value to `0x6A09_E667` |
| Keccak-f[1600] | `0x1000_0100 – 0x1000_01C7` | R/W | 25 lanes; lane `i`: low word at offset `8*i`, high word at `8*i + 4` |
| | `0x1000_01D0`, `0x1000_01D8` | W, R | `ctrl`, `status` |
| ML-KEM butterfly | `0x1000_0200`, `0x208`, `0x210` | W | `a`, `b`, `zeta`, 12 bits each |
| | `0x1000_0218`, `0x220`, `0x228` | R | `(a + zeta*b) mod 3329`, `(a - zeta*b) mod 3329`, `zeta*b mod 3329` |
| | `0x1000_0230` | R | Constant 3329 |
| AES-128 | `0x1000_0300 – 0x1000_030C` | W | Key, most significant byte first |
| | `0x1000_0310 – 0x1000_031C` | W | Plaintext |
| | `0x1000_0320`, `0x1000_0324` | W, R | `ctrl`, `status` |
| | `0x1000_0330 – 0x1000_033C` | R | Ciphertext |
| SHA-256 | `0x1000_0400 – 0x1000_043C` | W | 16 message words with padding, for messages up to 55 bytes |
| | `0x1000_0440`, `0x1000_0444` | W, R | `ctrl`, `status` |
| | `0x1000_0450 – 0x1000_046C` | R | 8 digest words |

### Control-flow integrity

Off after reset. Software sets bit 10 of `mseccfg` to enable it; the bit then stays set until reset. It is a custom feature of this core.

- A call (`jal` or `jalr` that writes `x1` or `x5`) stores its return address on a shadow stack that software cannot reach. A return (`jalr` from `x1` or `x5`) to any other address traps.
- The target of any other `jalr`, indirect calls included, must be a landing pad: `auipc x0, <any>`.
- A violation raises exception 18 with `mtval` = 2 (return address) or 1 (landing pad).
- The shadow stack holds 64 addresses. Enable the checks for code with up to 64 nested calls.
- With the checks on, a return takes two more clock cycles.
- Both privilege modes share the shadow stack, which follows one thread of execution.

## Differences from the earlier version (55 MHz)

| | Earlier | Now |
| :--- | :--- | :--- |
| Memory ports | Data in the same cycle as the address | Synchronous: `imem_en` or `dmem_re` with the address, data in the next cycle; `mem_req` is gone |
| `mem_stall` | The access of this cycle is not finished | The access presented before is not finished; the core presents nothing new |
| `mcycle` in debug mode | Counts | Stands still (`dcsr.stopcount` = 1) |
| Illegal `JALR` encoding from `x1` or `x5` with control-flow checks on | Return address checked first (cause 18) | Illegal instruction (cause 2) |

## Vendored dependencies

- `shared/mist_es/rtl/` holds the MIST-ES core with atomics and, as options, bit manipulation, AES and SHA-256 instructions and control-flow integrity.
- `shared/five_sipp_af/rtl/` holds the Keccak permutation and the butterfly.
- `shared/sw/` holds the linker script and `bin2hex.py`, which the scripts here use, and common programs of the OR5 cores,
  such as the floating-point tests of MIST-FE.
- `shared/mist_es/rtl/mist_es_axil.sv`, is an AXI4-Lite wrapper of MIST-ES.

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](../LICENSE).

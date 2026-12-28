# MIST-Q

**Post-quantum root-of-trust SoC**. Part of the OR5 Labs OR5 core family.

[![CI](https://github.com/OR5-LABS/mist_q/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/mist_q/actions/workflows/ci.yml)

> **Status: research prototype.** What has been tested is in [tests.md](../tests.md). It has had no security evaluation.

## Purpose

The family's security SoC: MIST-ES in its SECURE configuration plus memory-mapped PQC blocks.

| | |
|---|---|
| ISA | RV32IMACB with Zbc, Zcb, Zicond, Zkne and SHA-256 instructions (MIST-ES core, SECURE build) |
| Specialty | Hardware root of trust with post-quantum building blocks. |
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

## Limits of the security functions

- The random number register is a 32-bit LFSR with a fixed seed. It has no entropy and must not be used for key generation.
- AES has encryption only. The SHA-256 unit starts from the initial value every time, so it hashes messages of one block.
- The register file corrects single-bit errors; a double-bit error is not reported to software.
- The shadow stack holds 64 return addresses.
- The cycle counts of the crypto units do not depend on the data. There are no other measures against side channels.

## Differences from the earlier version (55 MHz)

| | Earlier | Now |
| :--- | :--- | :--- |
| Memory ports | Data in the same cycle as the address | Synchronous: `imem_en` or `dmem_re` with the address, data in the next cycle; `mem_req` is gone |
| `mem_stall` | The access of this cycle is not finished | The access presented before is not finished; the core presents nothing new |
| `mcycle` in debug mode | Counts | Stands still (`dcsr.stopcount` = 1) |
| Illegal `JALR` encoding from `x1` or `x5` with control-flow checks on | Return address checked first (cause 18) | Illegal instruction (cause 2) |

## Vendored dependencies

- `shared/mist_es/rtl/` holds the MIST-ES core with atomics and, as options, bit manipulation, AES and SHA-256 instructions and control-flow integrity. MIST-ES itself does not have these.
- `shared/five_sipp_af/rtl/` holds the Keccak permutation and the butterfly.
- Common test programs, linker script and `bin2hex.py` from the OR5 tree are vendored in `shared/sw/`.

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).

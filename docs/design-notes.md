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

- MIST-ES core with User mode, 8-region PMP and SECDED register file.
- Shadow stack and landing pads, enabled by software (see the README).
- Memory-mapped security block `rtl/mist_q_pqc.sv`: Keccak-f[1600], ML-KEM butterfly, AES-128 encryption, SHA-256 of one block, pseudo-random generator, capability register.

## Limits of the security functions

- The random number register is a 32-bit LFSR with a fixed seed. It has no entropy and must not be used for key generation.
- AES has encryption only. The SHA-256 unit starts from the initial value every time, so it hashes messages of one block.
- The register file corrects single-bit errors; a double-bit error is not reported to software.
- The shadow stack holds 64 return addresses.
- The cycle counts of the crypto units do not depend on the data. There are no other measures against side channels.

## Vendored dependencies

- `shared/mist_es/rtl/` holds the MIST-ES core with atomics, bit manipulation, AES and SHA-256 instructions and control-flow integrity. MIST-ES itself does not have these.
- `shared/three_sipp_esr/rtl/` holds the cells of the core: ALU, decoder, multiply/divide unit, register file, CSR file, PMP.
- Common test programs, linker script and `bin2hex.py` from the OR5 tree are vendored in `shared/sw/`.

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).

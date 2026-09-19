# Netra

**Post-quantum root-of-trust SoC**. Part of the OR5 Labs AstraV core family.

[![CI](https://github.com/OR5-LABS/netra/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/netra/actions/workflows/ci.yml)

> **Status: research prototype.** It builds, passes its own self-checking simulations and passes every official riscv-tests case it runs (see [Test status](#test-status)). It has not been through riscv-arch-test (RISCOF), formal verification or silicon, and is not yet production-ready.

## Purpose

The family's security SoC: Kavacha in its SECURE configuration plus memory-mapped PQC and entropy blocks.

| | |
|---|---|
| ISA | RV32IMAC + Zicsr (Kavacha, SECURE build); `misa` reads `0x40101107` (A, B, C, I, M, U) |
| Specialty | Hardware root of trust with post-quantum building blocks. |
| License | MIT |

## Microarchitecture

- Kavacha core with User mode, 8-region PMP and SECDED register file.
- Opt-in control-flow integrity: a hardware shadow stack (back edge) and landing-pad tracking (forward edge), enabled by the sticky `mseccfg` bit 10 (CFIE). A violation raises a software-check exception, `mcause` 18, with `mtval` 1 (missing landing pad) or 2 (forged return).
- Memory-mapped security block with an entropy source, capability/ID register and a sponge accelerator.
- Keccak-f[1600], AES and NTT leaf modules in `rtl/`.

## Build and test

Requirements: Icarus Verilog 12, Python 3 (with `numpy` for the FPU vectors), and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
./run_isa.sh               # official riscv-tests ISA suites (also run by run_tests.sh)
./security.sh              # U-mode, Smepmp MML and CFI privilege tests
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline, because most testbenches end with `$finish` and exit 0 even on failure. Some tests include deliberate negative controls, so a baseline can contain expected FAIL lines.

## Test status

Recorded in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 20 September 2026.

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 1 | 0 | Pass (baseline) |
| `run_isa.sh` | 0 | 116 | 0 | Pass (baseline) |
| `security.sh` | 0 | 6 | 0 | Pass (baseline) |

Every test script exits non-zero when its testbench reports `FAIL`, `TIMEOUT` or no verdict at all; each check was proved by corrupting an expected value in a throwaway copy and confirming the script then fails.

### Official RISC-V ISA tests

`./run_isa.sh` builds the unmodified [riscv-tests](https://github.com/riscv-software-src/riscv-tests) sources vendored in `third_party/compliance/` against the riscv-tests `p` environment retargeted to this SoC (`third_party/compliance/env_p/`) and runs them on the unmodified `tb/tb_netra.sv` + `rtl/netra_soc.sv`. A test passes only when the testbench sees `tohost == 1`.

| Suite | Passed | Failed | Skipped |
|---|---|---|---|
| `rv32ui` (RV32I base) | 41 | 0 | 1 |
| `rv32ui-c` (the same sources assembled for RV32IMAC, so the assembler emits compressed encodings) | 41 | 0 | 1 |
| `rv32um` (RV32M) | 8 | 0 | 0 |
| `rv32ua` (RV32A) | 10 | 0 | 0 |
| `rv32uc` (RV32C) | 0 | 0 | 1 |
| `rv32mi` (machine mode / privileged) | 16 | 0 | 0 |
| **Total** | **116** | **0** | **3** |

The three skipped cases are printed with their reason by `run_isa.sh` and are listed under [Known limitations](#known-limitations). The script also runs a negative control — `rv32ui/add` with test 2's expected sum corrupted — and fails if the core does not report that corruption, so a harness that silently passed everything would be caught.

## Known limitations

- User-mode access to Machine CSRs and `MRET` trap, Smepmp `mseccfg.MML` is enforced, and the CFI checks report `mcause` 18 (fixed 20 Sep 2026; checked by `security.sh`). The design has not had an independent security review.
- The CFI checks are **off after reset** and must be enabled by software (`mseccfg` bit 10). They used to be always on, which rejected conformant RV32I code: any indirect call or jump whose target is not a landing pad faulted, including the `jr` dispatch in the official riscv-tests trap handler.
- The SoC is Harvard-split: the data port can read IMEM but cannot write it, and instruction fetch is served only from the IMEM window. Three official tests therefore cannot run and are reported as skipped by `run_isa.sh`:
  - `rv32ui/fence_i` and `rv32ui-c/fence_i` — they store instructions into `.data` and jump to them (self-modifying code).
  - `rv32uc/rvc` — its test 6 stores to a word the test embeds in its own instruction stream and reads it back. The `rv32ui-c` suite covers the compressed encodings instead.
- Misaligned loads and stores complete in hardware (two bus beats) rather than trapping; `rv32mi/ma_addr` and `rv32ui/ma_data` both pass with that behavior.
- Only M and U privilege modes exist. `mstatus.MPP` is WARL and an attempt to select S-mode reads back as U; `mtvec` MODE is WARL and always reads 0 (direct mode only).
- The entropy source is a 32-bit LFSR, not a true random number generator. It is **not** a true random number generator and must not be used for key generation.
- No side-channel hardening or security evaluation has been done.
- No riscv-arch-test (RISCOF) results, riscv-formal proofs, coverage data, FPGA timing closure or ASIC results are published yet. The riscv-tests results above are not a substitute for RISCOF.

## Vendored dependencies

- Kavacha RTL (AstraV-era snapshot) is vendored in `shared/kavacha/rtl/`.
- Stateless datapath leaf cells from the AstraV-era Gandiva (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/gandiva/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/gandiva](https://github.com/OR5-LABS/gandiva).
- Common test programs, linker script and `bin2hex.py` from the AstraV tree are vendored in `shared/sw/`.
- The official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) ISA sources used by `run_isa.sh` are vendored unmodified in `third_party/compliance/riscv-tests/` with their BSD 3-clause `LICENSE`; only the `p` environment in `third_party/compliance/env_p/` is adapted to this SoC. See [`third_party/compliance/README.md`](third_party/compliance/README.md).

## Design notes

The original author notes are in [`docs/design-notes.md`](docs/design-notes.md). They have not been re-verified; where they disagree with this README, this README and the tests are authoritative.

## The AstraV family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).

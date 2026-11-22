# Vendored riscv-tests (official RISC-V ISA test suite)

`riscv-tests/` holds an unmodified subset of the official
[riscv-tests](https://github.com/riscv-software-src/riscv-tests) ISA sources —
only the suites MIST-Q's ISA claim covers:

| directory | contents |
|---|---|
| `riscv-tests/isa/rv32ui` | RV32I base integer tests (thin wrappers around `rv64ui`) |
| `riscv-tests/isa/rv32um` | RV32M multiply/divide tests |
| `riscv-tests/isa/rv32uc` | RV32C compressed test |
| `riscv-tests/isa/rv32ua` | RV32A atomics tests (wrappers around `rv64ua`) |
| `riscv-tests/isa/rv32mi` | machine-mode / privileged tests (wrappers around `rv64mi`, `rv64si`) |
| `riscv-tests/isa/rv64ui`, `rv64um`, `rv64ua`, `rv64uc`, `rv64mi`, `rv64si` | the test bodies the RV32 wrappers `#include` |
| `riscv-tests/isa/macros/scalar/test_macros.h` | the suite's shared test macros |
| `riscv-tests/LICENSE` | the riscv-tests license (BSD 3-clause, Regents of the University of California) |

Nothing in `riscv-tests/` is edited: the test bodies run exactly as published.

`env_p/` is the **only** adapted part — it is the riscv-tests `p` (physical
memory, no virtual memory) environment retargeted to the MIST-Q SoC:

* `riscv_test.h` — same reset sequence, trap vector and pass/fail protocol as
  `riscv-test-env/p/riscv_test.h`, but the verdict is a 32-bit `sw` to the SoC's
  memory-mapped `tohost` register at `0x2000_0000` (watched by `tb/tb_mist_q.sv`)
  instead of a `tohost` symbol polled by a host.
* `link.ld` — MIST-Q is Harvard-split, so `.text*` links into IMEM at `0x0` and
  `.tohost`/`.data`/`.bss` into DRAM at `0x8000_0000` (upstream puts everything
  at `0x8000_0000`).
* `encoding.h` — the subset of `riscv-test-env/encoding.h` these sources use
  (the upstream `env` submodule is not vendored).

`../../run_isa.sh` builds and runs all of it on the unmodified `tb_mist_q` +
`mist_q_soc`.

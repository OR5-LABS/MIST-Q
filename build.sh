#!/usr/bin/env bash
# ============================================================================
# build.sh — build & run MIST-Q (PQC root-of-trust SoC) in Verilator.
#
#   ./build.sh [sim|security|clean]
#
#   sim / default   build & run PQC RoT smoke test
#   security        run privilege & security verification (U-mode, Smepmp, CFI)
#   clean           remove simulation and build artifacts
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

VERILATOR="${VERILATOR:-verilator}"
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"
ACTION="${1:-sim}"
source rtl/files.sh

# ---- Toolchain Auto-Detection ----------------------------------------------
TC="${RISCV_TC:-}"
GCC=""
OBJCOPY=""

if [[ -n "$TC" && -x "$TC/riscv-none-elf-gcc" ]]; then
  GCC="$TC/riscv-none-elf-gcc"
  OBJCOPY="$TC/riscv-none-elf-objcopy"
elif [[ -n "$TC" && -x "$TC/riscv64-unknown-elf-gcc" ]]; then
  GCC="$TC/riscv64-unknown-elf-gcc"
  OBJCOPY="$TC/riscv64-unknown-elf-objcopy"
elif command -v riscv-none-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv-none-elf-gcc)
  OBJCOPY=$(command -v riscv-none-elf-objcopy)
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv64-unknown-elf-objcopy)
elif command -v riscv64-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-elf-gcc)
  OBJCOPY=$(command -v riscv64-elf-objcopy)
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv32-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv32-unknown-elf-objcopy)
fi

if [[ "$ACTION" == "clean" ]]; then
  rm -rf sim build programs/build *.vcd
  echo "Cleaned build and simulation artifacts."
  exit 0
fi

if [[ -z "$GCC" ]]; then
  echo "ERROR: RISC-V GCC not found. Install gcc-riscv64-unknown-elf or set RISCV_TC."
  exit 1
fi

mkdir -p sim build programs/build

# ---- Security Target -------------------------------------------------------
if [[ "$ACTION" == "security" ]]; then
  bash security.sh
  exit $?
fi

# ---- Smoke Simulation Target (Default / sim) -------------------------------
build_smoke() {
  # compile the smoke (.text.init at IMEM 0 via the shared link.ld)
  "$GCC" -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
    -T shared/sw/link.ld programs/mist_q_smoke.S -o programs/build/mist_q_smoke.elf
  "$OBJCOPY" -O binary -j .text programs/build/mist_q_smoke.elf programs/build/mist_q_smoke.bin
  "$PYTHON" shared/sw/bin2hex.py programs/build/mist_q_smoke.bin programs/build/mist_q_smoke.hex

  echo "Building MIST-Q SoC (MIST-ES SECURE + PQC block)..."
  "$VERILATOR" --binary --timing -j 2 -fno-life -Wno-fatal -Wno-lint --timescale 1ns/1ps --top-module tb_mist_q --Mdir sim/smoke_obj -o ../tb_mist_q \
    -I"$K" $F $P rtl/mist_q_soc.sv tb/tb_mist_q.sv > sim/verilate.log 2>&1 || { echo "verilator failed:"; tail -20 sim/verilate.log; exit 1; }

  echo "Running MIST-Q RoT smoke..."
  sim/tb_mist_q +IMEM="$(pwd)/programs/build/mist_q_smoke.hex" | tee sim/mist_q_smoke.log
  # $finish exits 0 even on a failing verdict, so grade the log.
  if grep -q '^\[TB\] PASS' sim/mist_q_smoke.log &&
     ! grep -qE '^\[TB\] (FAIL|TIMEOUT)' sim/mist_q_smoke.log; then
    exit 0
  fi
  echo "SMOKE: FAIL (no [TB] PASS verdict)"; exit 1
}

if [[ "$ACTION" == "sim" ]]; then
  build_smoke
  exit $?
fi

echo "Unknown action: $ACTION"
echo "Usage: ./build.sh [sim|security|clean]"
exit 1

#!/usr/bin/env bash
# security.sh — run the Kavacha SECURE privilege tests on the MIST-Q SoC:
#   sw/upriv_test.S  U-mode access to M-level CSRs and MRET must trap
#   sw/mml_test.S    Smepmp machine mode lockdown (mseccfg.MML) rules
#   sw/cfi_test.S    control-flow integrity: opt-in via mseccfg.CFIE, and a
#                    missing landing pad / forged return raises mcause 18
# Exits non-zero unless every test prints [TB] PASS (a build error, a FAIL, a
# TIMEOUT or a missing verdict all fail the script: $finish always exits 0).
set -uo pipefail
cd "$(dirname "$0")"

TC="${RISCV_TC:-}"
GCC=""
OBJCOPY=""
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"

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

if [[ -z "$GCC" ]]; then
  echo "ERROR: RISC-V GCC not found."
  exit 1
fi

VVP="${VVP:-vvp}"
mkdir -p sim programs/build
[ -x sim/tb_mist_q ] || bash build.sh > /dev/null || { echo "SECURITY: build.sh failed"; exit 1; }
status=0
for t in upriv mml cfi; do
  rm -f "sim/${t}.log"
  if ! "$GCC" -march=rv32imc_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0 \
         "sw/${t}_test.S" -o "programs/build/${t}.elf" ||
     ! "$OBJCOPY" -O binary -j .text "programs/build/${t}.elf" "programs/build/${t}.bin" ||
     ! "$PYTHON" shared/sw/bin2hex.py "programs/build/${t}.bin" "programs/build/${t}.hex" > /dev/null; then
    echo "SECURITY ${t}: FAIL (build error)"; status=1; continue
  fi
  "$VVP" sim/tb_mist_q +IMEM="$(pwd)/programs/build/${t}.hex" | tee "sim/${t}.log"
  if grep -q '^\[TB\] PASS' "sim/${t}.log" &&
     ! grep -qE '^\[TB\] (FAIL|TIMEOUT)' "sim/${t}.log"; then
    echo "SECURITY ${t}: PASS"
  else
    echo "SECURITY ${t}: FAIL"; status=1
  fi
done
exit $status

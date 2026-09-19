#!/usr/bin/env bash
# security.sh — run the Kavacha SECURE privilege tests on the Netra SoC:
#   sw/upriv_test.S  U-mode access to M-level CSRs and MRET must trap
#   sw/mml_test.S    Smepmp machine mode lockdown (mseccfg.MML) rules
# Exits non-zero unless every test prints [TB] PASS.
set -uo pipefail
cd "$(dirname "$0")"
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
VVP="${VVP:-vvp}"
[ -x sim/tb_netra ] || bash build.sh > /dev/null
status=0
for t in upriv mml; do
  "$GCC" -march=rv32imc_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0 \
    "sw/${t}_test.S" -o "programs/build/${t}.elf"
  "$OBJCOPY" -O binary -j .text "programs/build/${t}.elf" "programs/build/${t}.bin"
  python shared/sw/bin2hex.py "programs/build/${t}.bin" "programs/build/${t}.hex" > /dev/null
  "$VVP" sim/tb_netra +IMEM="$(pwd)/programs/build/${t}.hex" | tee "sim/${t}.log"
  if grep -q '^\[TB\] PASS' "sim/${t}.log"; then echo "SECURITY ${t}: PASS"; else echo "SECURITY ${t}: FAIL"; status=1; fi
done
exit $status

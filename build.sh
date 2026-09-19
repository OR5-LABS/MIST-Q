#!/usr/bin/env bash
# Build & run the Netra PQC root-of-trust smoke under Icarus Verilog.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# compile the smoke (.text.init at IMEM 0 via the shared link.ld)
"$GCC" -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/netra_smoke.S -o programs/build/netra_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/netra_smoke.elf programs/build/netra_smoke.bin
python shared/sw/bin2hex.py programs/build/netra_smoke.bin programs/build/netra_smoke.hex

echo "Building Netra SoC (Kavacha SECURE + PQC block)..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_netra \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" "$G/gandiva_regfile_ecc.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_csr.sv" "$G/gandiva_rvc.sv" \
  "$G/gandiva_immgen.sv" "$G/gandiva_branch.sv" "$G/gandiva_decode.sv" "$G/gandiva_pmp.sv" \
  shared/kavacha/rtl/kavacha_core.sv \
  rtl/trishul_keccak.sv rtl/netra_keccak32.sv \
  rtl/trishul_ntt.sv rtl/netra_ntt32.sv \
  rtl/netra_aes.sv rtl/netra_sha256.sv \
  rtl/netra_soc.sv tb/tb_netra.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Netra RoT smoke..."
"$VVP" sim/tb_netra +IMEM="$(pwd)/programs/build/netra_smoke.hex"

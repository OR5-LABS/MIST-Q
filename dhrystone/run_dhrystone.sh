#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &> /dev/null && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"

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
    GCC="riscv-none-elf-gcc"
    OBJCOPY="riscv-none-elf-objcopy"
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
    GCC="riscv64-unknown-elf-gcc"
    OBJCOPY="riscv64-unknown-elf-objcopy"
elif command -v riscv64-elf-gcc &>/dev/null; then
    GCC="riscv64-elf-gcc"
    OBJCOPY="riscv64-elf-objcopy"
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
    GCC="riscv32-unknown-elf-gcc"
    OBJCOPY="riscv32-unknown-elf-objcopy"
else
    echo "ERROR: RISC-V GCC not found."
    exit 1
fi

echo "========================================="
echo " Building Dhrystone for MIST-Q (RV32IMAC) "
echo "========================================="

cd "$SCRIPT_DIR"
mkdir -p build

COMMON_CFLAGS="-march=rv32imac_zicsr -mabi=ilp32 -O2 -ffreestanding -ffunction-sections -fdata-sections -fno-builtin -fno-common -Wall -nostdlib -nostartfiles"
INCLUDES="-I. -I../bench/common"
DHRY_CFLAGS="-DTIME -DRISCV -DNUM_RUNS=1000 -Wno-implicit-int -Wno-implicit-function-declaration"

SRCS=(
    "dhry_1.c"
    "dhry_2.c"
    "dhrystone_support.c"
    "../bench/common/printf.c"
    "../bench/common/syscalls.c"
    "../bench/common/crt0.S"
)

$GCC $COMMON_CFLAGS $INCLUDES $DHRY_CFLAGS -T ../bench/common/bench.ld -Wl,--gc-sections -o build/dhrystone.elf "${SRCS[@]}" -lgcc
$OBJCOPY -O binary build/dhrystone.elf build/dhrystone.bin
python3 ../shared/sw/bin2hex.py build/dhrystone.bin build/dhrystone.hex

echo "[BUILD] Created build/dhrystone.hex"
echo ""

echo "========================================="
echo " Running Dhrystone Simulation            "
echo "========================================="

make -C "$ROOT/bench" run-mist_q-dhrystone HEX_FILE="$SCRIPT_DIR/build/dhrystone.hex" TIMEOUT_CYCLES=300000000

grep -aqE '^\[BENCH\] dhrystone .* PASS$' "$ROOT/bench/results/mist_q/dhrystone.log" ||
  { echo "Dhrystone: FAIL (see bench/results/mist_q/dhrystone.log)"; exit 1; }
echo "Dhrystone: PASS"

echo "Done."

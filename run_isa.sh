#!/usr/bin/env bash
# run_isa.sh -- build & run the OFFICIAL riscv-tests suites for the ISA MIST-Q
# claims (RV32IMAC + Zicsr, on the vendored AstraV-era Kavacha core in SECURE
# mode): rv32ui rv32um rv32uc rv32ua rv32mi, plus "rv32ui-c": the rv32ui
# sources assembled for RV32IMAC so the assembler emits compressed encodings
# (c.addi/c.lw/c.sw/c.j/c.beqz/...) throughout the base integer suite.
#
# The test sources in third_party/compliance/riscv-tests are unmodified. Only
# the environment is adapted (third_party/compliance/env_p): the riscv-tests
# "p" environment retargeted to the MIST-Q SoC -- .text* linked into IMEM at
# 0x0, .data/.bss into DRAM at 0x8000_0000, and the verdict written as a
# 32-bit store to the memory-mapped tohost register at 0x2000_0000. The tests
# run on the unmodified tb/tb_mist_q.sv + rtl/mist_q_soc.sv.
#
# PASS = the testbench prints "[TB] PASS" (tohost == 1) with no FAIL/TIMEOUT.
# Tests that cannot run on this SoC are listed in SKIP below with the reason
# and reported as SKIP -- never dropped silently.
#
# Usage: ./run_isa.sh [suite ...]        (default: all six suites)
# Exits non-zero if any test fails to build, does not PASS, or if the
# negative control does not behave as designed.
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
CMP=third_party/compliance; ENV=$CMP/env_p
SUITES="${*:-rv32ui rv32ui-c rv32um rv32uc rv32ua rv32mi}"
TIMEOUT_CYCLES="${TIMEOUT_CYCLES:-200000}"
OUT=build/isa
mkdir -p $OUT sim

# suite/test -> the reason it cannot run on this SoC (reported as SKIP).
declare -A SKIP=(
  [rv32ui/fence_i]="self-modifying code: the test stores instructions into its .data section and jumps to them. MIST-Q fetches only from IMEM -- the data port cannot write IMEM, and a fetch at a DRAM address is served by the IMEM window -- so the modified instructions are never fetched (verified: the jump lands in unrelated IMEM words and traps)"
  [rv32ui-c/fence_i]="same as rv32ui/fence_i (same source, assembled for RV32IMAC)"
  [rv32uc/rvc]="its test 6 stores to the word 'data' that the test embeds in its own instruction stream (.text.init) and reads it back. IMEM is not writable through the MIST-Q data port, so the readback returns the unmodified word. The rv32ui-c suite above covers the compressed encodings on writable data"
)

echo "== Compiling tb_mist_q (build.sh) =="
bash build.sh > $OUT/build.log 2>&1 || { echo "build.sh failed (see $OUT/build.log)"; exit 1; }

# build one test: $1 = source .S, $2 = output stem. Returns non-zero on error.
build_one() {
  local src="$1" stem="$2" march="$3"
  $GCC -march="$march" -mabi=ilp32 -static -fno-pic -nostdlib -nostartfiles \
       -Wl,--no-relax -I $ENV -I $CMP/riscv-tests/isa/macros/scalar \
       -T $ENV/link.ld "$src" -o "$stem.elf" 2> "$stem.cc.log" || return 1
  # Harvard split: .text* -> IMEM image, .tohost/.data -> DRAM image.
  $OBJCOPY -O binary -j .text.init -j .text -j .rodata "$stem.elf" "$stem.imem.bin" || return 1
  $OBJCOPY -O binary -j .tohost -j .data "$stem.elf" "$stem.dram.bin" || return 1
  python3 shared/sw/bin2hex.py "$stem.imem.bin" "$stem.imem.hex" > /dev/null || return 1
  python3 shared/sw/bin2hex.py "$stem.dram.bin" "$stem.dram.hex" > /dev/null || return 1
  return 0
}

pass=0; fail=0; skip=0; failed=""
for d in $SUITES; do
  # riscv-tests builds the C suite with the C extension enabled; the rest with
  # plain RV32IMA + Zicsr/Zifencei (the assembler must not emit compressed ops
  # in the non-C suites).
  case "$d" in
    rv32uc|*-c) MARCH=rv32imac_zicsr_zifencei ;;
    *)          MARCH=rv32ima_zicsr_zifencei ;;
  esac
  for src in $CMP/riscv-tests/isa/${d%-c}/*.S; do
    [ -f "$src" ] || continue
    t=$(basename "$src" .S)
    if [ -n "${SKIP[$d/$t]+x}" ]; then
      printf "  %-20s SKIP (%s)\n" "$d/$t" "${SKIP[$d/$t]}"; skip=$((skip+1)); continue
    fi
    if ! build_one "$src" "$OUT/$d-$t" "$MARCH"; then
      printf "  %-20s FAIL [build error, see %s]\n" "$d/$t" "$OUT/$d-$t.cc.log"
      fail=$((fail+1)); failed="$failed $d/$t"; continue
    fi
    res=$($VVP sim/tb_mist_q +IMEM=$OUT/$d-$t.imem.hex +DMEM=$OUT/$d-$t.dram.hex \
              +TIMEOUT=$TIMEOUT_CYCLES 2>&1)
    echo "$res" > $OUT/$d-$t.sim.log
    if echo "$res" | grep -q '^\[TB\] PASS' && ! echo "$res" | grep -qE '^\[TB\] (FAIL|TIMEOUT)'; then
      printf "  %-20s PASS\n" "$d/$t"; pass=$((pass+1))
    else
      why=$(echo "$res" | grep -oE 'tohost = 0x[0-9a-f]+|\[TB\] TIMEOUT' | head -1)
      printf "  %-20s FAIL [%s; last line: %s]\n" "$d/$t" "${why:-no verdict}" \
             "$(echo "$res" | tail -n 1)"
      fail=$((fail+1)); failed="$failed $d/$t"
    fi
  done
done
echo "==== ISA: $pass passed, $fail failed, $skip skipped of $((pass+fail+skip)) (p env) ===="

# Negative control: rv32ui/add with test 2's expected sum corrupted (0 -> 1)
# must be reported by the core as failing test 2 -- tohost = (2<<1)|1 = 5.
# This proves the harness really executes the test bodies (a broken
# environment that jumped straight to RVTEST_PASS would be caught here).
neg_ok=0
sed 's/TEST_RR_OP( 2,  add, 0x00000000, 0x00000000, 0x00000000 )/TEST_RR_OP( 2,  add, 0x00000001, 0x00000000, 0x00000000 )/' \
  $CMP/riscv-tests/isa/rv64ui/add.S > $OUT/neg_add_body.S
{ echo '#include "riscv_test.h"'; echo '#undef RVTEST_RV64U'; echo '#define RVTEST_RV64U RVTEST_RV32U'; \
  echo '#include "neg_add_body.S"'; } > $OUT/neg_add.S
if ! cmp -s $OUT/neg_add_body.S $CMP/riscv-tests/isa/rv64ui/add.S &&
   build_one $OUT/neg_add.S $OUT/neg_add rv32ima_zicsr_zifencei; then
  $VVP sim/tb_mist_q +IMEM=$OUT/neg_add.imem.hex +DMEM=$OUT/neg_add.dram.hex \
       +TIMEOUT=$TIMEOUT_CYCLES > $OUT/neg_add.sim.log 2>&1
  grep -q 'tohost = 0x00000005' $OUT/neg_add.sim.log && neg_ok=1
fi
if [ $neg_ok = 1 ]; then
  echo "negative control (corrupted rv32ui/add test 2): correctly reported tohost=5"
else
  echo "negative control UNEXPECTED: corrupted rv32ui/add was not reported as test 2 failing"
  failed="$failed negative-control"
fi

if [ -n "$failed" ]; then echo "FAILED:$failed"; exit 1; fi
[ "$pass" -gt 0 ] || { echo "no tests ran"; exit 1; }
exit 0

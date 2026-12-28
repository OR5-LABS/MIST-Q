#!/usr/bin/env bash
# run_cfi.sh — control-flow integrity: random programs with right and wrong calls, returns and indirect jumps on the scalar
# core, every instruction compared with a separate model (verif/cfi). SEEDS=<n> programs (default 24), FIRST=<first seed>.
set -uo pipefail
cd "$(dirname "$0")"
PRE=""; for p in ${RISCV_TC:+"$RISCV_TC/riscv-none-elf-"} riscv-none-elf- riscv64-unknown-elf- riscv64-elf-; do command -v "${p}gcc" > /dev/null && { PRE=$p; break; }; done
[ -n "$PRE" ] || { echo "ERROR: RISC-V GCC not found."; exit 1; }
source rtl/files.sh; mkdir -p sim/cfi; rm -f sim/cfi/*
for s in 0 1; do      # 1: random wait states and wrong bits in the register file
  ${VERILATOR:-verilator} --binary --timing -j 2 -O3 -fno-life -Wno-fatal -Wno-lint -I$K -GSTALL=$s -GFLIP=$s --top-module tb_cfi --Mdir sim/cfi_obj$s $F verif/spike/dut.sv verif/cfi/tb_cfi.sv > sim/cfi_build.log 2>&1 || { tail -20 sim/cfi_build.log; exit 1; }
done
export PRE
one(){ p=sim/cfi/$1
  python3 verif/cfi/gen.py $1 60 $p.S && "${PRE}gcc" -march=rv32imac_zicsr_zba_zbc -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0 $p.S -o $p.elf && "${PRE}objcopy" -O binary -j .text $p.elf $p.bin && python3 shared/sw/bin2hex.py $p.bin $p.hex > /dev/null &&
  sim/cfi_obj$(($1 % 2))/Vtb_cfi +HEX=$p.hex +SEED=$1 > $p.log 2>&1; grep -q '^OK' $p.log || { echo "program $1:"; head -4 $p.log; } > $p.bad; [ -s $p.bad ] || rm -f $p.bad; }
export -f one; n=${SEEDS:-24} a=${FIRST:-1}; seq $a $((a+n-1)) | xargs -P"${J:-$(nproc)}" -I{} bash -c 'one {}'
cat sim/cfi/*.bad 2>/dev/null | head -20
ok=$(cat sim/cfi/*.log | grep -c '^OK')
cat sim/cfi/*.log | grep '^OK' | sed 's/[^0-9 ]//g' | awk '{for(i=1;i<=NF;i++) s[i]+=$i} END{printf "checks on in %d programs; ",s[11]; printf "%d instructions, %d calls, %d returns, %d indirect jumps; refused: %d missing pads, %d returns; %d calls on a full stack, %d returns on an empty one; %d interrupts, %d cycles one waited for a pad\n",s[1],s[2],s[3],s[4],s[5],s[6],s[7],s[8],s[9],s[10]}'
on=$(cat sim/cfi/*.log | grep -c "^OK.*checks on: 1$")
if [ "$ok" = "$n" ] && [ $((on * 10)) -ge $((n * 9)) ]; then echo "CFI: PASS ($n programs)"; else echo "CFI: FAIL ($((n-ok)) of $n programs)"; exit 1; fi

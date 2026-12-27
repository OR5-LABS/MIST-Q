#!/usr/bin/env bash
# run_arch.sh - the rules of the privileged specification, atomics and control-flow integrity on the
# MIST-ES core with a CLINT (shared/mist_es/rtl/mist_es_soc.sv), and test vectors for the crypto blocks.
# Every program checks itself; $finish always exits 0, so the verdict lines are graded.
set -uo pipefail
cd "$(dirname "$0")"
PRE=""; for p in ${RISCV_TC:+"$RISCV_TC/riscv-none-elf-"} riscv-none-elf- riscv64-unknown-elf- riscv64-elf-; do command -v "${p}gcc" > /dev/null && { PRE=$p; break; }; done
[ -n "$PRE" ] || { echo "ERROR: RISC-V GCC not found."; exit 1; }
G=shared/three_sipp_esr/rtl K=shared/mist_es/rtl; mkdir -p sim programs/build; status=0
V="verilator --binary --timing -j 2 -fno-life -Wno-fatal -Wno-lint --timescale 1ns/1ps"
CELLS="$G/three_sipp_esr_pkg.sv"; for m in alu regfile regfile_ecc muldiv csr rvc immgen branch decode pmp; do CELLS="$CELLS $G/three_sipp_esr_$m.sv"; done
for s in 0 1; do d=""; [ $s = 1 ] && d=-DMIST_ES_SECURE
  $V $d --top-module tb_mist_es --Mdir sim/arch$s -I$G -I$K $CELLS $K/mist_es_core.sv $K/mist_es_debug.sv $K/mist_es_soc.sv tb/tb_mist_es.sv > sim/arch$s.log 2>&1 || { tail -20 sim/arch$s.log; exit 1; }
done
one(){ # name, SECURE, source, defines
  "${PRE}gcc" $4 -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0 "sw/$3" -o "programs/build/$1.elf" && "${PRE}objcopy" -O binary -j .text "programs/build/$1.elf" "programs/build/$1.bin" &&
  python3 shared/sw/bin2hex.py "programs/build/$1.bin" "programs/build/$1.hex" > /dev/null || { echo "ARCH $1: FAIL (build error)"; status=1; return; }
  sim/arch$2/Vtb_mist_es +IMEM="programs/build/$1.hex" > "sim/$1.log" 2>&1
  if grep -q '^\[TB\] PASS' "sim/$1.log"; then echo "ARCH $1: PASS"; else grep '^\[TB\]' "sim/$1.log" | tail -1 | sed 's/FAIL/failed/'; echo "ARCH $1: FAIL"; status=1; fi; }
one machine 0 arch_test.S ""
one secure 1 arch_test.S -DSECURE
one cfi_irq 1 cfi_irq_test.S ""
$V --top-module tb_crypto --Mdir sim/crypto shared/five_sipp_af/rtl/five_sipp_af_keccak.sv shared/five_sipp_af/rtl/five_sipp_af_ntt.sv rtl/mist_q_{keccak32,ntt32,aes,sha256}.sv tests/crypto/tb_crypto.sv > sim/crypto.log 2>&1 || { tail -20 sim/crypto.log; exit 1; }
sim/crypto/Vtb_crypto +VEC=tests/crypto/vectors.txt | tee sim/crypto.run.log | grep -E "^AES|^CRYPTO|^block"
grep -q '^CRYPTO: PASS' sim/crypto.run.log || status=1
exit $status

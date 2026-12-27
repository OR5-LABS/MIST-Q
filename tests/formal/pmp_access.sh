#!/usr/bin/env bash
# pmp_access.sh <work dir> [shared dir] [cover] : unbounded proof (k-induction) of pmp_access.sv, SECURE=1 with
# N PMP entries (default 8). "cover" instead shows that each kind of fault can really happen.
# The product of the multiplier is replaced by an arbitrary value: no property depends on it.
# Needs yosys with the slang frontend, yosys-smtbmc and an SMT solver (SOLVER, default boolector).
set -uo pipefail
W=$1; H=$(cd "$(dirname "$0")" && pwd); R=${2:-$H/../../shared}; M=${3:-prove}; N=${N:-8}; K=${K:-3}; T=${T:-5}; S=${SOLVER:-boolector}; rm -rf "$W"; mkdir -p "$W"; mkdir "$W/rtl"; cp "$R"/mist_es/rtl/mist_es_core.sv "$R"/three_sipp_esr/rtl/three_sipp_esr_{pkg,alu,branch,csr,decode,immgen,muldiv,pmp,regfile,regfile_ecc,rvc}.sv "$W/rtl"
python3 - "$W/rtl" "$H/pmp_access.sv" "$N" <<'PY'
import sys
def change(f, o, n):
    s = open(f).read(); assert s.count(o) == 1, (f, o); open(f, "w").write(s.replace(o, n))
r = sys.argv[1]; f = r + "/mist_es_core.sv"
s = open(f).read(); i = s.rindex("endmodule"); open(f, "w").write(s[:i] + open(sys.argv[2]).read() + s[i:])
change(f, "localparam int NPMP = 8;", "localparam int NPMP = %s;" % sys.argv[3])
change(r + "/three_sipp_esr_muldiv.sv", "wire signed [65:0] prod_full = a_ext * b_ext;", "wire signed [65:0] prod_full;")
PY
# OLD=1: without the supporting facts, for RTL that does not have these registers
D=""; [ $M = cover ] && D="-D FV_COVER"; [ -n "${OLD:-}" ] && D="$D -D FV_OLD"
yosys -q -l $W/yosys.log -p "read_slang --single-unit --allow-use-before-declare --top mist_es_core $D -G SECURE=1 -I $W/rtl $W/rtl/three_sipp_esr_pkg.sv $(ls $W/rtl/*.sv | grep -v -e _pkg -e mist_es_core | tr '\n' ' ') $W/rtl/mist_es_core.sv; prep -flatten -top mist_es_core; setundef -undriven -anyseq; chformal -lower; memory_map -formal; opt -full; async2sync; dffunmap; opt_clean; write_smt2 -wires $W/m.smt2" > /dev/null 2>&1 || { echo "ELABORATION FAILED"; grep -m5 -i error $W/yosys.log; exit 1; }
if [ $M = cover ]; then yosys-smtbmc --noprogress -s $S -c -t 20 $W/m.smt2 > $W/cover.txt 2>&1; grep -E 'Reached|Unreached|Status' $W/cover.txt; exit; fi
yosys-smtbmc --noprogress -s $S -t $T --dump-vcd $W/base.vcd $W/m.smt2 > $W/base.txt 2>&1; b=$(grep -oE 'Status: \w+' $W/base.txt | tail -1)
yosys-smtbmc --noprogress -s $S -i -t $K --dump-vcd $W/ind.vcd $W/m.smt2 > $W/ind.txt 2>&1; i=$(grep -oE 'Status: \w+' $W/ind.txt | tail -1)
grep -h 'Assert failed' $W/base.txt $W/ind.txt | head -4
[ "$b $i" = "Status: PASSED Status: PASSED" ] && { echo "PMP access, $N entries: PROVED (k=$K)"; exit 0; }; echo "PMP access, $N entries: NOT PROVED (base ${b#Status: }, induction ${i#Status: }, k=$K)"; exit 1

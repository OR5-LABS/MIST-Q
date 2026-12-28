# vivado -mode batch -source scripts/build.tcl -tclargs <firmware.mem> <CLK_MHZ> <out dir> [data memory in KB, default 32]
# Exits non-zero (and writes no bitstream) if timing is not met.
lassign $argv mem mhz out dkb
if {$dkb eq ""} { set dkb 32 }
set root [file normalize [file join [file dirname [info script]] ..]]
set rtl  [file normalize $root/../../rtl]
set cells [file normalize $root/../../shared/mist_es/rtl]
file mkdir $out
file copy -force [file normalize $mem] $out/firmware.mem
cd $out
set f {}
foreach m {pkg alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc xb core} { lappend f $cells/mist_es_$m.sv }
read_verilog -sv $f
foreach m {keccak32 ntt32 aes sha256 pqc} { lappend q $rtl/mist_q_$m.sv }
read_verilog -sv $q
read_verilog -sv [list $rtl/../shared/five_sipp_af/rtl/five_sipp_af_keccak.sv $rtl/../shared/five_sipp_af/rtl/five_sipp_af_ntt.sv $root/rtl/arty_soc.sv $root/rtl/arty_top.sv]
read_xdc $root/rtl/arty_a7_100t.xdc
read_mem firmware.mem
synth_design -top arty_top -part xc7a100tcsg324-1 -include_dirs [list $cells $rtl] -generic CLK_MHZ=$mhz -generic DRAM_KB=$dkb
opt_design -directive Explore
place_design -directive ExtraTimingOpt
phys_opt_design -directive AggressiveExplore
route_design -directive AggressiveExplore
phys_opt_design -directive AggressiveExplore
report_utilization     -file util.rpt
report_utilization     -hierarchical -file util_hier.rpt
report_timing_summary  -file timing.rpt
report_timing -max_paths 30 -nworst 1 -unique_pins -file paths.rpt
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
puts "RESULT clk=${mhz}MHz WNS=$wns WHS=$whs"
if {$wns < 0 || $whs < 0} { puts "ERROR: timing not met, do not use this bitstream"; exit 1 }
write_bitstream -force core.bit

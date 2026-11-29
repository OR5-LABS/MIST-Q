# dv/cocotb/Makefile — cocotb + Verilator verification for MIST-Q
TOPLEVEL_LANG = verilog
SIM ?= verilator
TOPLEVEL = mist_q_soc
MODULE = test_mist_q_cocotb
override VLT_VERSION := 5.049

ROOT := $(abspath ../..)
R := $(ROOT)/rtl
G := $(ROOT)/shared/three_sipp_esr/rtl
M := $(ROOT)/shared/mist_es/rtl

VERILOG_SOURCES = \
	$(G)/three_sipp_esr_pkg.sv \
	$(G)/three_sipp_esr_alu.sv \
	$(G)/three_sipp_esr_regfile.sv \
	$(G)/three_sipp_esr_regfile_ecc.sv \
	$(G)/three_sipp_esr_muldiv.sv \
	$(G)/three_sipp_esr_csr.sv \
	$(G)/three_sipp_esr_rvc.sv \
	$(G)/three_sipp_esr_immgen.sv \
	$(G)/three_sipp_esr_branch.sv \
	$(G)/three_sipp_esr_decode.sv \
	$(G)/three_sipp_esr_pmp.sv \
	$(M)/mist_es_core.sv \
	$(R)/five_sipp_af_keccak.sv \
	$(R)/mist_q_keccak32.sv \
	$(R)/five_sipp_af_ntt.sv \
	$(R)/mist_q_ntt32.sv \
	$(R)/mist_q_aes.sv \
	$(R)/mist_q_sha256.sv \
	$(R)/mist_q_soc.sv

EXTRA_ARGS += -I$(G) -I$(M) -I$(R) \
	--timing --coverage-line \
	-Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-PINMISSING -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD

PLUSARGS += +verilator+coverage+file+$(ROOT)/sim/cov_cocotb.dat

include $(shell cocotb-config --makefiles)/Makefile.sim

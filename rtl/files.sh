# sourced by the scripts: K = directory of the scalar core, F = all RTL files of the core in compile order, P = the security block
K=shared/mist_es/rtl; F=$K/mist_es_pkg.sv; for m in alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc xb core; do F="$F $K/mist_es_$m.sv"; done
P=""; for m in shared/five_sipp_af/rtl/five_sipp_af_{keccak,ntt} rtl/mist_q_{keccak32,ntt32,aes,sha256,pqc}; do P="$P $m.sv"; done

// ============================================================================
// mist_q_ntt32.sv — 32-bit MMIO wrapper around the verified Five-SIPP-AF Kyber
// (ML-KEM, FIPS-203) NTT butterfly core (five_sipp_af_ntt.sv, q = 3329).
//
// One Cooley-Tukey butterfly per access:
//   res_a = (a + zeta*b) mod q
//   res_b = (a - zeta*b) mod q   (canonical [0, q-1])
// All operands/results are <= 12 bits, so unlike Keccak there is no 64-bit
// lane splitting: each register maps to a single 32-bit word (low 12 bits
// meaningful). The inner core's read path is purely combinational — results
// settle in the same cycle after a/b/zeta are latched, so there is no busy.
//
// Sub-block address map (offset within the NTT window):
//   0x00 W  a        (low 12 bits latched)
//   0x08 W  b        (low 12 bits latched)
//   0x10 W  zeta     (low 12 bits latched)
//   0x18 R  res_a    = (a + zeta*b) mod q
//   0x20 R  res_b    = (a - zeta*b) mod q
//   0x28 R  prod_mod = (zeta*b) mod q
//   0x30 R  q        (constant 3329)
// ============================================================================
`default_nettype none

module mist_q_ntt32 (
  input  logic        clk,
  input  logic        rst,
  input  logic [11:0] addr,     // offset within the NTT window
  input  logic [31:0] wdata,
  input  logic        we,       // 32-bit write strobe (one cycle)
  output logic [31:0] rdata
);

  // The inner Five-SIPP-AF NTT core uses a 6-bit (64-byte) window on addr[5:3].
  logic [5:0]  n_addr;
  logic [63:0] n_wdata;
  logic        n_we;
  logic [63:0] n_rdata;

  five_sipp_af_ntt u_ntt (
    .clk(clk), .rst(rst),
    .addr(n_addr), .wdata(n_wdata), .we(n_we),
    .rdata(n_rdata)
  );

  // Only the low 6 bits of the wrapper offset select the inner register.
  assign n_addr  = addr[5:0];
  assign n_wdata = {52'h0, wdata[11:0]};
  assign n_we    = we;

  // 12-bit results zero-extended into the 32-bit data bus.
  assign rdata = {20'h0, n_rdata[11:0]};

endmodule

`default_nettype wire

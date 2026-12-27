// ============================================================================
// mist_q_soc.sv — "MIST-Q": a post-quantum Root-of-Trust core.
//
// MIST-Q is the OR5 family's SECURITY / PQC class — the OpenTitan- and
// PQShield-analogue. It composes VERIFIED family pieces into one secure enclave:
//   * mist_es_core in SECURE mode  — M/U privilege, 8-region PMP (ePMP), and
//     SECDED-ECC-protected GPRs (fault + tamper resistance);
//   * a memory-mapped PQC block (this file) with a fixed-seed pseudo-random generator (not for keys),
//     a capability/ID register that advertises the PQC root-of-trust, and a
//     SHA-3-style sponge-mix accelerator (the hook for a full Keccak-f[1600] +
//     Kyber-NTT drop-in, both of which already exist as leaf modules in Five-SIPP-AF).
//
// Address map (family-consistent):  IMEM @0 · PQC @0x1000_0000 · tohost
// @0x2000_0000 · DRAM @0x8000_0000. MIST-ES itself is UNTOUCHED — this is a new
// top-level, so there is zero regression risk to the existing cores.
// ============================================================================
`include "three_sipp_esr_pkg.sv"

module mist_q_soc
  import three_sipp_esr_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 8192,
  parameter int unsigned DRAM_WORDS = 8192,
  parameter logic [XLEN-1:0] PQC_BASE    = 32'h1000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000,
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   tohost,
  output logic              tohost_we,
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val
);
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1];
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1];

  logic [XLEN-1:0] imem_addr, imem_rdata;
  logic [XLEN-1:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic            dmem_re, dmem_we;
  logic [3:0]      dmem_be;

  // ---- secure core (SECURE=1: M/U + PMP + regfile ECC) ---------------------
  mist_es_core #(.SECURE(1'b1)) u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0),
    .mem_stall(1'b0),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val),
    // Debug Module unused in this RoT top (tie off)
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(),
    .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'h0), .dbg_ar_wdata(32'h0),
    .dbg_ar_rdata(), .dbg_ar_done()
  );

  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = imem_addr[$clog2(IMEM_WORDS)+1:2];
  assign imem_rdata = imem[imem_idx];

  // ==========================================================================
  // PQC security block  (base 0x1000_0000)
  //   +0x00 R  prng     — pseudo-random word (fixed seed, predictable: never use it for keys)
  //   +0x04 R  capid    — 0x50510001  ("PQ" v1): advertises the PQC root-of-trust
  //   +0x08 W  hashin   — absorb a word into the sponge mix
  //   +0x08 R  hashout  — squeeze the current digest word
  //   +0x0C W  hashrst  — write 0 to reset the sponge to the IV
  // ==========================================================================
  localparam logic [31:0] CAP_ID   = 32'h5051_0001;         // "PQ" + version 1
  localparam logic [31:0] SPONGE_IV = 32'h6A09_E667;        // SHA-2 IV, reused as seed
  logic [31:0] prng_state;                                   // 32-bit maximal LFSR
  logic [31:0] sponge;                                       // running digest word

  wire [3:0]  pqc_off = dmem_addr[3:0];
  wire        in_pqc  = (dmem_addr[31:16] == PQC_BASE[31:16]);

  // ---- real Keccak-f[1600] sub-block (verified Five-SIPP-AF core, 32-bit wrapped)
  //   PQC_BASE + 0x100 .. + 0x1DF : 25 lanes (i*8 low, i*8+4 high),
  //   ctrl @ +0x1D0, status @ +0x1D8. Selected when PQC offset[11:8] == 1.
  wire         in_keccak = in_pqc && (dmem_addr[11:8] == 4'h1);
  wire [11:0]  keccak_off = {4'h0, dmem_addr[7:0]}; // window offset into wrapper
  wire [31:0]  keccak_rdata;
  wire         keccak_busy;

  mist_q_keccak32 u_keccak32 (
    .clk(clk), .rst(rst),
    .addr(keccak_off),
    .wdata(dmem_wdata),
    .we(dmem_we && in_keccak),
    .rdata(keccak_rdata),
    .busy(keccak_busy)
  );

  // ---- real Kyber (ML-KEM) NTT butterfly sub-block (verified Five-SIPP-AF core,
  //   32-bit wrapped). PQC_BASE + 0x200 window; selected when offset[11:8]==2.
  //   +0x00 W a · +0x08 W b · +0x10 W zeta · +0x18 R res_a · +0x20 R res_b ·
  //   +0x28 R prod_mod · +0x30 R q(=3329). Single-cycle combinational reads.
  wire         in_ntt   = in_pqc && (dmem_addr[11:8] == 4'h2);
  wire [11:0]  ntt_off  = {4'h0, dmem_addr[7:0]};
  wire [31:0]  ntt_rdata;

  mist_q_ntt32 u_ntt32 (
    .clk(clk), .rst(rst),
    .addr(ntt_off),
    .wdata(dmem_wdata),
    .we(dmem_we && in_ntt),
    .rdata(ntt_rdata)
  );

  // ---- AES-128 (FIPS-197) block-cipher sub-block (new mist_q-owned module).
  //   PQC_BASE + 0x300 window; selected when offset[11:8] == 3.
  //   Multi-cycle (fixed 12 cycles), DIT constant-time. See mist_q_aes.sv.
  wire         in_aes  = in_pqc && (dmem_addr[11:8] == 4'h3);
  wire [11:0]  aes_off = {4'h0, dmem_addr[7:0]};
  wire [31:0]  aes_rdata;
  wire         aes_busy;

  mist_q_aes u_aes (
    .clk(clk), .rst(rst),
    .addr(aes_off),
    .wdata(dmem_wdata),
    .we(dmem_we && in_aes),
    .rdata(aes_rdata),
    .busy(aes_busy)
  );

  // ---- SHA-256 (FIPS-180-4) compression sub-block (new mist_q-owned module).
  //   PQC_BASE + 0x400 window; selected when offset[11:8] == 4.
  //   Multi-cycle (fixed 65 cycles), DIT constant-time. See mist_q_sha256.sv.
  wire         in_sha  = in_pqc && (dmem_addr[11:8] == 4'h4);
  wire [11:0]  sha_off = {4'h0, dmem_addr[7:0]};
  wire [31:0]  sha_rdata;
  wire         sha_busy;

  mist_q_sha256 u_sha256 (
    .clk(clk), .rst(rst),
    .addr(sha_off),
    .wdata(dmem_wdata),
    .we(dmem_we && in_sha),
    .rdata(sha_rdata),
    .busy(sha_busy)
  );

  wire [31:0] pqc_rdata =
        in_keccak          ? keccak_rdata :
        in_ntt             ? ntt_rdata    :
        in_aes             ? aes_rdata    :
        in_sha             ? sha_rdata    :
        (pqc_off == 4'h0)  ? prng_state   :
        (pqc_off == 4'h4)  ? CAP_ID       :
        (pqc_off == 4'h8)  ? sponge       : 32'h0;

  // ---- memory decode -------------------------------------------------------
  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        dmem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (dmem_addr < IMEM_WORDS*4);
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = dmem_addr[$clog2(IMEM_WORDS)+1:2];

  assign dmem_rdata = in_dram ? dram[dram_idx]
                    : in_pqc  ? pqc_rdata
                    : in_imem ? imem[imem_didx] : 32'h0;

  logic            tohost_we_r;
  logic [XLEN-1:0] tohost_r;
  assign tohost    = tohost_r;
  assign tohost_we = tohost_we_r;

  wire [XLEN-1:0] cur_word = dram[dram_idx];
  wire [XLEN-1:0] merged_word = {
    dmem_be[3] ? dmem_wdata[31:24] : cur_word[31:24],
    dmem_be[2] ? dmem_wdata[23:16] : cur_word[23:16],
    dmem_be[1] ? dmem_wdata[15:8]  : cur_word[15:8],
    dmem_be[0] ? dmem_wdata[7:0]   : cur_word[7:0]
  };

  // a read of the PRNG port advances it (Galois LFSR, poly 0x80000057)
  wire prng_read = dmem_re && in_pqc && !in_keccak && !in_ntt && !in_aes && !in_sha && (pqc_off == 4'h0);
  wire [31:0] lfsr_next = prng_state[0] ? ((prng_state >> 1) ^ 32'h8000_0057)
                                        : (prng_state >> 1);

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (rst) begin
      prng_state <= 32'hACE1_2345;   // non-zero seed
      sponge     <= SPONGE_IV;
    end else begin
      if (prng_read) prng_state <= lfsr_next;
      if (dmem_we) begin
        if (in_dram) dram[dram_idx] <= merged_word;
        else if (in_pqc && !in_keccak && !in_ntt && !in_aes && !in_sha && pqc_off == 4'h8)
          // SHA-3-style absorb: rotl(digest XOR input, 7) + golden-ratio const
          sponge <= (( (sponge ^ dmem_wdata) << 7) | ((sponge ^ dmem_wdata) >> 25))
                    + 32'h9E37_79B9;
        else if (in_pqc && !in_keccak && !in_ntt && !in_aes && !in_sha && pqc_off == 4'hC)
          sponge <= SPONGE_IV;        // reset the sponge
        else if (dmem_addr == TOHOST_ADDR) begin
          tohost_r <= dmem_wdata; tohost_we_r <= 1'b1;
        end
      end
    end
  end
endmodule

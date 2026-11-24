// =============================================================================
// bench_top.sv — Benchmark SoC wrapper for Verilator (MIST-Q RV32IMAC RoT SoC).
//
// Functionally identical to mist_q_soc but:
//   • IMEM enlarged to 64 KB (16384 words) /* verilator public_flat_rw */
//   • DRAM enlarged to 64 KB (16384 words) at 0x8000_0000 /* verilator public_flat_rw */
//   • Memories annotated /* verilator public_flat_rw */ for C++ hex preloading
//   • tohost / tohost_we exposed as top-level outputs
//   • Integrates mist_es_core (SECURE=1) + PQC subsystem (TRNG, Keccak, NTT, AES, SHA256)
//
// Address map:
//   IMEM   0x0000_0000 – 0x0000_FFFF  (64 KB, 16384 words)
//   PQC    0x1000_0000 – 0x1000_0FFF  (TRNG, Keccak-1600, NTT, AES-128, SHA-256)
//   tohost 0x2000_0000
//   DRAM   0x8000_0000 – 0x8000_FFFF  (64 KB, 16384 words)
// =============================================================================
`include "three_sipp_esr_pkg.sv"

module bench_top
  import three_sipp_esr_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 16384,   // 64 KB
  parameter int unsigned DRAM_WORDS = 16384,   // 64 KB
  parameter logic [XLEN-1:0] PQC_BASE    = 32'h1000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000,
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000
)(
  input  logic clk,
  input  logic rst,
  // JTAG / dummy pins for interface compatibility
  input  logic tck,
  input  logic tms,
  input  logic tdi,
  output logic tdo,
  // Benchmark outputs
  output logic [XLEN-1:0] tohost,
  output logic            tohost_we,
  output logic            retire_valid,
  output logic [XLEN-1:0] retire_pc
);
  assign tdo = 1'b0;

  // ---- Memories (exposed for Verilator C++ loader) -------------------------
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1] /* verilator public_flat_rw */;
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1] /* verilator public_flat_rw */;

  // ---- Core wires ----------------------------------------------------------
  logic [XLEN-1:0] imem_addr, imem_rdata;
  logic [XLEN-1:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic            dmem_re, dmem_we;
  logic [3:0]      dmem_be;

  logic [XLEN-1:0] retire_instr, retire_rd_val;
  logic            retire_rd_we;
  logic [4:0]      retire_rd;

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
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(),
    .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'h0), .dbg_ar_wdata(32'h0),
    .dbg_ar_rdata(), .dbg_ar_done()
  );

  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = imem_addr[$clog2(IMEM_WORDS)+1:2];
  assign imem_rdata = imem[imem_idx];

  // ==========================================================================
  // PQC / entropy security block  (base 0x1000_0000)
  // ==========================================================================
  localparam logic [31:0] CAP_ID    = 32'h5051_0001;        // "PQ" + version 1
  localparam logic [31:0] SPONGE_IV = 32'h6A09_E667;        // SHA-2 IV, reused as seed
  logic [31:0] trng_state;                                  // 32-bit maximal LFSR
  logic [31:0] sponge;                                      // running digest word

  wire [3:0]  pqc_off = dmem_addr[3:0];
  wire        in_pqc  = (dmem_addr[31:16] == PQC_BASE[31:16]);

  // Keccak-f[1600] sub-block
  wire         in_keccak = in_pqc && (dmem_addr[11:8] == 4'h1);
  wire [11:0]  keccak_off = {4'h0, dmem_addr[7:0]};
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

  // Kyber (ML-KEM) NTT sub-block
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

  // AES-128 sub-block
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

  // SHA-256 sub-block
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
        (pqc_off == 4'h0)  ? trng_state   :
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

  wire trng_read = dmem_re && in_pqc && !in_keccak && !in_ntt && !in_aes && !in_sha && (pqc_off == 4'h0);
  wire [31:0] lfsr_next = trng_state[0] ? ((trng_state >> 1) ^ 32'h8000_0057)
                                        : (trng_state >> 1);

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (rst) begin
      trng_state <= 32'hACE1_2345;
      sponge     <= SPONGE_IV;
    end else begin
      if (trng_read) trng_state <= lfsr_next;
      if (dmem_we) begin
        if (in_dram) dram[dram_idx] <= merged_word;
        else if (in_pqc && !in_keccak && !in_ntt && !in_aes && !in_sha && pqc_off == 4'h8)
          sponge <= (( (sponge ^ dmem_wdata) << 7) | ((sponge ^ dmem_wdata) >> 25))
                    + 32'h9E37_79B9;
        else if (in_pqc && !in_keccak && !in_ntt && !in_aes && !in_sha && pqc_off == 4'hC)
          sponge <= SPONGE_IV;
        else if (dmem_addr == TOHOST_ADDR) begin
          tohost_r <= dmem_wdata; tohost_we_r <= 1'b1;
        end
      end
    end
  end
endmodule

// ============================================================================
// mist_q_soc.sv — "MIST-Q": a post-quantum Root-of-Trust core.
//
// The MIST-ES core with SECURE=1 (User mode, 8-region PMP with Smepmp, control-flow
// integrity, register file with error correction) and the security block
// mist_q_pqc.sv, with simple memories for simulation. All reads are synchronous: address in one
// cycle, data in the next.
//
// Address map (family-consistent):  IMEM @0 · PQC @0x1000_0000 · tohost
// @0x2000_0000 · DRAM @0x8000_0000.
// ============================================================================
`include "mist_es_pkg.sv"

module mist_q_soc
  import mist_es_pkg::*;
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
  logic            imem_en, dmem_re, dmem_we;
  logic [3:0]      dmem_be;

  // ---- secure core: User mode, PMP, register file with ECC, B, crypto, control-flow integrity
  mist_es_core #(.SECURE(1'b1), .XB(1'b1), .ZK(1'b1), .CFI(1'b1)) u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_en(imem_en), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0),
    .mem_stall(1'b0),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val), .wr_we(), .wr_rd(), .wr_val(),
    // Debug Module unused in this RoT top (tie off)
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(),
    .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'h0), .dbg_ar_wdata(32'h0),
    .dbg_ar_rdata(), .dbg_ar_done(),
    // no vector unit
    .vec_active(), .vec_instr(), .vec_rs1(), .vec_rs2(), .vec_vs_off(), .vec_done(1'b0), .vec_trap(1'b0), .vec_cause(4'd0),
    .vec_rd_we(1'b0), .vec_rd_val(32'd0), .vec_dirty(1'b0), .vec_addr(32'd0), .vec_re(1'b0), .vec_we(1'b0), .vec_wdata(32'd0)
  );

  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = imem_addr[$clog2(IMEM_WORDS)+1:2];
  always_ff @(posedge clk) if (imem_en) imem_rdata <= imem[imem_idx];

  // ---- security block at PQC_BASE: see mist_q_pqc.sv -------------------------
  wire        in_pqc = (dmem_addr[31:16] == PQC_BASE[31:16]);
  wire [31:0] pqc_rdata;
  mist_q_pqc u_pqc (
    .clk(clk), .rst(rst), .addr(dmem_addr[11:0]),
    .re(dmem_re && in_pqc), .we(dmem_we && in_pqc),
    .wdata(dmem_wdata), .rdata(pqc_rdata)
  );

  // ---- memory decode -------------------------------------------------------
  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        dmem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (dmem_addr < IMEM_WORDS*4);
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = dmem_addr[$clog2(IMEM_WORDS)+1:2];

  always_ff @(posedge clk)
    if (dmem_re) dmem_rdata <= in_dram ? dram[dram_idx]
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

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (!rst && dmem_we) begin
      if (in_dram) dram[dram_idx] <= merged_word;
      else if (dmem_addr == TOHOST_ADDR) begin
        tohost_r <= dmem_wdata; tohost_we_r <= 1'b1;
      end
    end
  end
endmodule

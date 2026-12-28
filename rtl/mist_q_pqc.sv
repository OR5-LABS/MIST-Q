// ============================================================================
// mist_q_pqc.sv - the security block of MIST-Q: Keccak-f[1600], the ML-KEM (Kyber)
// NTT butterfly, AES-128 encryption, SHA-256 of one block, and a few registers.
//
// 1 KB window; `we` and `re` are asserted only for addresses in the window:
//   0x000  R  prng      pseudo-random word (fixed seed, predictable: never use it for keys); a read advances it
//   0x004  R  capid     0x5051_0001
//   0x008  RW mixer     mixes written words into a 32-bit value; not a cryptographic hash
//   0x00C  W  mixer reset
//   0x100  mist_q_keccak32   0x200  mist_q_ntt32   0x300  mist_q_aes   0x400  mist_q_sha256
// Reads are combinational; the SoC registers rdata together with the memories. The butterfly needs three
// clock edges from the write of an operand to a read of the result, less than the core does.
// ============================================================================
module mist_q_pqc (
  input  logic        clk,
  input  logic        rst,
  input  logic [11:0] addr,
  input  logic        re,
  input  logic        we,
  input  logic [31:0] wdata,
  output logic [31:0] rdata
);
  localparam logic [31:0] CAP_ID   = 32'h5051_0001;         // "PQ" + version 1
  localparam logic [31:0] SPONGE_IV = 32'h6A09_E667;        // SHA-2 IV, reused as seed
  logic [31:0] prng_state;                                   // 32-bit maximal LFSR
  logic [31:0] sponge;                                       // running digest word

  wire [3:0]  pqc_off = addr[3:0];
  wire        in_regs = (addr[11:8] == 4'h0);
  // ---- real Keccak-f[1600] sub-block (verified Five-SIPP-AF core, 32-bit wrapped)
  //   PQC_BASE + 0x100 .. + 0x1DF : 25 lanes (i*8 low, i*8+4 high),
  //   ctrl @ +0x1D0, status @ +0x1D8. Selected when PQC offset[11:8] == 1.
  wire         in_keccak = (addr[11:8] == 4'h1);
  wire [11:0]  keccak_off = {4'h0, addr[7:0]}; // window offset into wrapper
  wire [31:0]  keccak_rdata;
  wire         keccak_busy;

  mist_q_keccak32 u_keccak32 (
    .clk(clk), .rst(rst),
    .addr(keccak_off),
    .wdata(wdata),
    .we(we && in_keccak),
    .rdata(keccak_rdata),
    .busy(keccak_busy)
  );

  // ---- real Kyber (ML-KEM) NTT butterfly sub-block (verified Five-SIPP-AF core,
  //   32-bit wrapped). PQC_BASE + 0x200 window; selected when offset[11:8]==2.
  //   +0x00 W a · +0x08 W b · +0x10 W zeta · +0x18 R res_a · +0x20 R res_b ·
  //   +0x28 R prod_mod · +0x30 R q(=3329). Results three clock edges after an operand.
  wire         in_ntt   = (addr[11:8] == 4'h2);
  wire [11:0]  ntt_off  = {4'h0, addr[7:0]};
  wire [31:0]  ntt_rdata;

  mist_q_ntt32 u_ntt32 (
    .clk(clk), .rst(rst),
    .addr(ntt_off),
    .wdata(wdata),
    .we(we && in_ntt), .re(re && in_ntt),
    .rdata(ntt_rdata)
  );

  // ---- AES-128 (FIPS-197) block-cipher sub-block (new mist_q-owned module).
  //   PQC_BASE + 0x300 window; selected when offset[11:8] == 3.
  //   Multi-cycle (11 cycles), DIT constant-time. See mist_q_aes.sv.
  wire         in_aes  = (addr[11:8] == 4'h3);
  wire [11:0]  aes_off = {4'h0, addr[7:0]};
  wire [31:0]  aes_rdata;
  wire         aes_busy;

  mist_q_aes u_aes (
    .clk(clk), .rst(rst),
    .addr(aes_off),
    .wdata(wdata),
    .we(we && in_aes),
    .rdata(aes_rdata),
    .busy(aes_busy)
  );

  // ---- SHA-256 (FIPS-180-4) compression sub-block (new mist_q-owned module).
  //   PQC_BASE + 0x400 window; selected when offset[11:8] == 4.
  //   Multi-cycle (64 cycles), DIT constant-time. See mist_q_sha256.sv.
  wire         in_sha  = (addr[11:8] == 4'h4);
  wire [11:0]  sha_off = {4'h0, addr[7:0]};
  wire [31:0]  sha_rdata;
  wire         sha_busy;

  mist_q_sha256 u_sha256 (
    .clk(clk), .rst(rst),
    .addr(sha_off),
    .wdata(wdata),
    .we(we && in_sha),
    .rdata(sha_rdata),
    .busy(sha_busy)
  );

  assign rdata =
        in_keccak          ? keccak_rdata :
        in_ntt             ? ntt_rdata    :
        in_aes             ? aes_rdata    :
        in_sha             ? sha_rdata    :
        (pqc_off == 4'h0)  ? prng_state   :
        (pqc_off == 4'h4)  ? CAP_ID       :
        (pqc_off == 4'h8)  ? sponge       : 32'h0;

  // a read of the PRNG port advances it (Galois LFSR, poly 0x80000057)
  wire prng_read = re && in_regs && (pqc_off == 4'h0);
  wire [31:0] lfsr_next = prng_state[0] ? ((prng_state >> 1) ^ 32'h8000_0057)
                                        : (prng_state >> 1);


  always_ff @(posedge clk) begin
    if (rst) begin
      prng_state <= 32'hACE1_2345;   // non-zero seed
      sponge     <= SPONGE_IV;
    end else begin
      if (prng_read) prng_state <= lfsr_next;
      if (we && in_regs && pqc_off == 4'h8)
        // absorb: rotl(value XOR input, 7) + golden-ratio constant
        sponge <= (((sponge ^ wdata) << 7) | ((sponge ^ wdata) >> 25)) + 32'h9E37_79B9;
      else if (we && in_regs && pqc_off == 4'hC)
        sponge <= SPONGE_IV;
    end
  end
endmodule

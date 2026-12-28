// ============================================================================
// five_sipp_af_ntt.sv — Kyber NTT butterfly accelerator (q = 3329).
//
// Computes one Cooley-Tukey butterfly per access:
//   result_a = (a + zeta·b) mod q
//   result_b = (a - zeta·b) mod q     (in canonical [0, q-1] form)
//
// Kyber (FIPS-203) uses 256-point NTT over Z_q with q=3329; this block is
// the inner kernel of polynomial multiplication used by all Kyber operations
// (Encaps/Decaps inner products, BaseMul, etc.).
//
// Memory map (block-local offset):
//   0x00 W   a       (low 12 bits)
//   0x08 W   b       (low 12 bits)
//   0x10 W   zeta    (low 12 bits)
//   0x18 R   res_a   = (a + zeta·b) mod q
//   0x20 R   res_b   = (a - zeta·b) mod q
//   0x28 R   prod_mod = (zeta·b) mod q
//   0x30 R   q       (constant = 3329)
//
// The product and its reduction end in registers: a result is right from the third clock edge
// after the edge that writes the last operand. A read before that returns an old value.
// (The MIST-Q core needs at least three cycles from a store to the read of the next load.)
// ============================================================================

`default_nettype none

module five_sipp_af_ntt (
  input  wire logic        clk, rst,
  input  wire logic [5:0]  addr,        // 64-byte window
  input  wire logic [63:0] wdata,
  input  wire logic        we,
  output logic [63:0] rdata
);

  localparam logic [11:0] Q = 12'd3329;

  logic [11:0] a_r, b_r, zeta_r;

  always_ff @(posedge clk) begin
    if (rst) begin
      a_r <= 12'h0; b_r <= 12'h0; zeta_r <= 12'h0;
    end else if (we) begin
      case (addr[5:3])
        3'd0: a_r    <= (wdata[11:0] < Q) ? wdata[11:0] : (wdata[11:0] - Q);
        3'd1: b_r    <= (wdata[11:0] < Q) ? wdata[11:0] : (wdata[11:0] - Q);
        3'd2: zeta_r <= (wdata[11:0] < Q) ? wdata[11:0] : (wdata[11:0] - Q);
        default: ;
      endcase
    end
  end

  // Barrett reduction: t = floor(prod * 5039 / 2^24) is the quotient or one less, so the
  // remainder r is below 2 q. 5039 = floor(2^24 / 3329). Checked for all products below q^2.
  // The constants are sums of powers of two: 5039 = 4096 + 1024 - 64 - 16 - 1, of which the first
  // three are added behind the multiplier, and 3329 = 4096 - 512 - 256 + 1.
  (* use_dsp = "yes" *) wire  [23:0] prod = zeta_r * b_r;
  (* use_dsp = "no" *)  logic [30:0] pm_q;                       // prod * (4096 + 1024 - 64) / 64
  (* use_dsp = "no" *)  logic [12:0] r_q;                        // zeta * b mod q, or q more
  logic [23:0] prod_q;
  (* use_dsp = "no" *)  wire  [36:0] pm = {pm_q, 6'd0} - {9'd0, prod_q, 4'd0} - {13'd0, prod_q};
  wire  [12:0] t  = pm[36:24];
  (* use_dsp = "no" *)  wire  [4:0]  t3 = t[4:0] + {t[3:0], 1'b0};      // the bits of t * 768 from bit 8 on
  always_ff @(posedge clk) begin
    prod_q <= prod;
    pm_q   <= {1'b0, prod, 6'd0} + {3'd0, prod, 4'd0} - {7'd0, prod};
    r_q    <= {prod_q[12] ^ t[0], prod_q[11:0]} + {t3, 8'd0} - t;               // minus t * 3329, low 13 bits
  end

  wire  [12:0] r_s      = r_q - {1'b0, Q};
  wire  [11:0] prod_mod = r_s[12] ? r_q[11:0] : r_s[11:0];
  wire  [12:0] sum      = {1'b0, a_r} + {1'b0, prod_mod};
  wire  [13:0] sum_s    = {1'b0, sum} - {2'b0, Q};
  wire  [11:0] res_a    = sum_s[13] ? sum[11:0] : sum_s[11:0];
  wire  [12:0] dif      = {1'b0, a_r} - {1'b0, prod_mod};
  wire  [11:0] res_b    = dif[12] ? dif[11:0] + Q : dif[11:0];

  always_comb begin
    case (addr[5:3])
      3'd3:    rdata = {52'h0, res_a};
      3'd4:    rdata = {52'h0, res_b};
      3'd5:    rdata = {52'h0, prod_mod};
      3'd6:    rdata = {52'h0, Q};
      default: rdata = 64'h0;
    endcase
  end

endmodule

`default_nettype wire

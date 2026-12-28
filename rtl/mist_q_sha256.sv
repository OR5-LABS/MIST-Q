// ============================================================================
// mist_q_sha256.sv — SHA-256 (FIPS-180-4) compression accelerator, MMIO block.
//
// A MIST_Q-owned crypto accelerator: compresses ONE 512-bit message block from
// the standard SHA-256 initialization vector and returns the 8-word (256-bit)
// digest. Multi-cycle, one message-schedule/round per clock. Like AES this is
// intrinsically DATA-INDEPENDENT-TIMING: the compression is exactly 64 rounds
// with no data-dependent branching, so cycle count is identical for all inputs.
// A DIT-enforce flag (ctrl bit1) is latched and checked by an assertion that the
// round counter never skips — a functional constant-time guarantee.
//
// Sub-block address map (12-bit offset within the SHA window, base 0x1000_0400):
//   0x00..0x3C W  m[0]..m[15]  the sixteen 32-bit big-endian message words
//   0x40       W  ctrl         bit0 = start, bit1 = DIT-enforce
//   0x44       R  status       bit0 = busy
//   0x50..0x6C R  h[0]..h[7]   the eight 32-bit digest words
//
// KAT (verified): one-block padded "abc" =
//   m = { 0x61626380, 0*14..., 0x00000018 }
//   -> ba7816bf 8f01cfea 414140de 5dae2223 b00361a3 96177a9c b410ff61 f20015ad
// ============================================================================
`default_nettype none

module mist_q_sha256 (
  input  wire logic        clk,
  input  wire logic        rst,
  input  wire logic [11:0] addr,     // offset within the SHA window
  input  wire logic [31:0] wdata,
  input  wire logic        we,       // 32-bit write strobe (one cycle)
  output logic [31:0] rdata,
  output logic        busy
);

  // ---- round constants K[0..63] -------------------------------------------
  function automatic logic [31:0] kconst(input logic [5:0] i);
    case (i)
      6'd0:  kconst=32'h428a2f98; 6'd1:  kconst=32'h71374491; 6'd2:  kconst=32'hb5c0fbcf; 6'd3:  kconst=32'he9b5dba5;
      6'd4:  kconst=32'h3956c25b; 6'd5:  kconst=32'h59f111f1; 6'd6:  kconst=32'h923f82a4; 6'd7:  kconst=32'hab1c5ed5;
      6'd8:  kconst=32'hd807aa98; 6'd9:  kconst=32'h12835b01; 6'd10: kconst=32'h243185be; 6'd11: kconst=32'h550c7dc3;
      6'd12: kconst=32'h72be5d74; 6'd13: kconst=32'h80deb1fe; 6'd14: kconst=32'h9bdc06a7; 6'd15: kconst=32'hc19bf174;
      6'd16: kconst=32'he49b69c1; 6'd17: kconst=32'hefbe4786; 6'd18: kconst=32'h0fc19dc6; 6'd19: kconst=32'h240ca1cc;
      6'd20: kconst=32'h2de92c6f; 6'd21: kconst=32'h4a7484aa; 6'd22: kconst=32'h5cb0a9dc; 6'd23: kconst=32'h76f988da;
      6'd24: kconst=32'h983e5152; 6'd25: kconst=32'ha831c66d; 6'd26: kconst=32'hb00327c8; 6'd27: kconst=32'hbf597fc7;
      6'd28: kconst=32'hc6e00bf3; 6'd29: kconst=32'hd5a79147; 6'd30: kconst=32'h06ca6351; 6'd31: kconst=32'h14292967;
      6'd32: kconst=32'h27b70a85; 6'd33: kconst=32'h2e1b2138; 6'd34: kconst=32'h4d2c6dfc; 6'd35: kconst=32'h53380d13;
      6'd36: kconst=32'h650a7354; 6'd37: kconst=32'h766a0abb; 6'd38: kconst=32'h81c2c92e; 6'd39: kconst=32'h92722c85;
      6'd40: kconst=32'ha2bfe8a1; 6'd41: kconst=32'ha81a664b; 6'd42: kconst=32'hc24b8b70; 6'd43: kconst=32'hc76c51a3;
      6'd44: kconst=32'hd192e819; 6'd45: kconst=32'hd6990624; 6'd46: kconst=32'hf40e3585; 6'd47: kconst=32'h106aa070;
      6'd48: kconst=32'h19a4c116; 6'd49: kconst=32'h1e376c08; 6'd50: kconst=32'h2748774c; 6'd51: kconst=32'h34b0bcb5;
      6'd52: kconst=32'h391c0cb3; 6'd53: kconst=32'h4ed8aa4a; 6'd54: kconst=32'h5b9cca4f; 6'd55: kconst=32'h682e6ff3;
      6'd56: kconst=32'h748f82ee; 6'd57: kconst=32'h78a5636f; 6'd58: kconst=32'h84c87814; 6'd59: kconst=32'h8cc70208;
      6'd60: kconst=32'h90befffa; 6'd61: kconst=32'ha4506ceb; 6'd62: kconst=32'hbef9a3f7; 6'd63: kconst=32'hc67178f2;
      default: kconst=32'h0;
    endcase
  endfunction

  function automatic logic [31:0] rotr(input logic [31:0] x, input int n);
    rotr = (x >> n) | (x << (32-n));
  endfunction

  // initial hash values (SHA-256 IV)
  localparam logic [31:0] IV0=32'h6a09e667, IV1=32'hbb67ae85, IV2=32'h3c6ef372, IV3=32'ha54ff53a;
  localparam logic [31:0] IV4=32'h510e527f, IV5=32'h9b05688c, IV6=32'h1f83d9ab, IV7=32'h5be0cd19;

  // ---- message schedule window: 16 rolling words --------------------------
  logic [31:0] w [0:15];      // sliding window of the last 16 schedule words
  logic [31:0] hkw;           // h + K[round] + W[round], prepared in the cycle before the round
  logic        fin;           // the cycle after the last round: add the initial value
  logic [31:0] a,b,c,d,e,f,g,h;
  logic [31:0] h0,h1,h2,h3,h4,h5,h6,h7;   // final digest
  logic [6:0]  round;         // 0..64
  logic        busy_r;
  logic        dit_r;

  assign busy = busy_r;

  wire is_start = we && (addr[7:0] == 8'h40) && wdata[0];

  // current schedule word W[t]: for t<16 it's the loaded message word (w[t]);
  // for t>=16 it is computed from the window. We keep the window so that at
  // round t the array holds W[t-16..t-1]; w[15] is W[t-1], w[0] is W[t-16].
  logic [31:0] s0m, s1m, w_new;
  always_comb begin
    // For the first 16 rounds we consume w[round] directly; but we implement a
    // uniform sliding window: at every round the word consumed is w[0], and we
    // shift in either the raw message word (first 16) or the computed one.
    s0m   = rotr(w[1],7)  ^ rotr(w[1],18) ^ (w[1] >> 3);
    s1m   = rotr(w[14],17) ^ rotr(w[14],19) ^ (w[14] >> 10);
    w_new = w[0] + s0m + w[9] + s1m;
  end

  // round compression combinational terms (use current a..h and wt)
  logic [31:0] S1, ch, temp1, S0, maj, temp2;
  always_comb begin
    S1    = rotr(e,6) ^ rotr(e,11) ^ rotr(e,25);
    ch    = (e & f) ^ ((~e) & g);
    temp1 = hkw + S1 + ch;
    S0    = rotr(a,2) ^ rotr(a,13) ^ rotr(a,22);
    maj   = (a & b) ^ (a & c) ^ (b & c);
    temp2 = S0 + maj;
  end

  integer li;
  always_ff @(posedge clk) begin
    if (rst) begin
      busy_r <= 1'b0; round <= 7'd0; dit_r <= 1'b0; fin <= 1'b0; hkw <= 32'h0;
      for (li=0; li<16; li=li+1) w[li] <= 32'h0;
      a<=0;b<=0;c<=0;d<=0;e<=0;f<=0;g<=0;h<=0;
      h0<=0;h1<=0;h2<=0;h3<=0;h4<=0;h5<=0;h6<=0;h7<=0;
    end else begin
      // The digest is there one cycle after busy falls: before a load that follows the
      // status read can see it.
      fin <= 1'b0;
      if (fin) begin
        h0 <= IV0 + a; h1 <= IV1 + b; h2 <= IV2 + c; h3 <= IV3 + d;
        h4 <= IV4 + e; h5 <= IV5 + f; h6 <= IV6 + g; h7 <= IV7 + h;
      end
      // load message words while idle
      if (we && !busy_r && (addr[7:0] <= 8'h3C) && (addr[1:0]==2'b00)) begin
        w[addr[5:2]] <= wdata;
      end

      if (is_start && !busy_r) begin
        a<=IV0; b<=IV1; c<=IV2; d<=IV3; e<=IV4; f<=IV5; g<=IV6; h<=IV7;
        round  <= 7'd0;
        busy_r <= 1'b1;
        hkw    <= IV7 + kconst(6'd0) + w[0];
        dit_r  <= wdata[1];
        // w[] already holds the 16 message words; window is ready for round 0.
      end else if (busy_r) begin
        // one compression round; unconditional advance (no early-out).
        a <= temp1 + temp2;
        b <= a;
        c <= b;
        d <= c;
        e <= d + temp1;
        f <= e;
        g <= f;
        h <= g;
        hkw <= g + kconst(round[5:0] + 6'd1) + w[1];
        // slide the schedule window: drop w[0], shift down, append new word.
        for (li=0; li<15; li=li+1) w[li] <= w[li+1];
        w[15] <= w_new;

        if (round == 7'd63) begin
          fin    <= 1'b1;
          busy_r <= 1'b0;
        end
        round <= round + 7'd1;
      end
    end
  end

  // DIT self-check: round must advance by exactly 1 each busy cycle.
`ifndef SYNTHESIS
  logic [6:0] round_q;
  always_ff @(posedge clk) round_q <= round;
  always_ff @(posedge clk) begin
    if (!rst && dit_r && busy_r && (round != 7'd0)) begin
      if (round !== (round_q + 7'd1)) begin
        $error("mist_q_sha256 DIT violation: round jumped %0d -> %0d", round_q, round);
      end
    end
  end
`endif

  // ---- reads ---------------------------------------------------------------
  always_comb begin
    rdata = 32'h0;
    case (addr[7:0])
      8'h44: rdata = {31'h0, busy_r};
      8'h50: rdata = h0;
      8'h54: rdata = h1;
      8'h58: rdata = h2;
      8'h5C: rdata = h3;
      8'h60: rdata = h4;
      8'h64: rdata = h5;
      8'h68: rdata = h6;
      8'h6C: rdata = h7;
      default: rdata = 32'h0;
    endcase
  end

endmodule

`default_nettype wire

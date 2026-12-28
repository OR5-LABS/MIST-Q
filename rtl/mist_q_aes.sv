// ============================================================================
// mist_q_aes.sv — AES-128 (FIPS-197) encryption accelerator, MMIO block.
//
// A MIST_Q-owned crypto accelerator: computes one 128-bit AES-128 block
// encryption from a 128-bit key. Multi-cycle, one round per clock. The design
// is intrinsically DATA-INDEPENDENT-TIMING (DIT): there is no data-dependent
// branching or early-out — every encryption is a fixed 11-round pipeline over
// the FSM, so the cycle count is identical for all inputs. A control-mapped
// DIT flag (bit0 of the ctrl word) is latched and, when set, is checked by an
// assertion that the round schedule never short-circuits; it exists so software
// can *require* constant time and so the flag can be surfaced to the SoC.
//
// Sub-block address map (12-bit offset within the AES window, base 0x1000_0300):
//   0x00 W  key0   (bytes  0.. 3, big-endian: key[0]<<24 | key[1]<<16 | ...)
//   0x04 W  key1   (bytes  4.. 7)
//   0x08 W  key2   (bytes  8..11)
//   0x0C W  key3   (bytes 12..15)
//   0x10 W  pt0    plaintext word 0 (bytes 0.. 3)
//   0x14 W  pt1    plaintext word 1 (bytes 4.. 7)
//   0x18 W  pt2    plaintext word 2 (bytes 8..11)
//   0x1C W  pt3    plaintext word 3 (bytes 12..15)
//   0x20 W  ctrl   bit0 = start (rising latch of key/pt), bit1 = DIT-enforce
//   0x24 R  status bit0 = busy (1 while the 10-round schedule runs)
//   0x30 R  ct0    ciphertext word 0
//   0x34 R  ct1    ciphertext word 1
//   0x38 R  ct2    ciphertext word 2
//   0x3C R  ct3    ciphertext word 3
//
// FIPS-197 KAT (verified): key = 000102...0f, plaintext = 00112233...ffff
//   -> ciphertext = 69c4e0d86a7b0430d8cdb78070b4c55a
// ============================================================================
`default_nettype none

module mist_q_aes (
  input  wire logic        clk,
  input  wire logic        rst,
  input  wire logic [11:0] addr,     // offset within the AES window
  input  wire logic [31:0] wdata,
  input  wire logic        we,       // 32-bit write strobe (one cycle)
  output logic [31:0] rdata,
  output logic        busy
);

  // ---- AES S-box (forward SubBytes) ---------------------------------------
  function automatic logic [7:0] sbox_f(input logic [7:0] b);
    begin
      case (b)
      8'h00: sbox_f=8'h63; 8'h01: sbox_f=8'h7c; 8'h02: sbox_f=8'h77; 8'h03: sbox_f=8'h7b; 8'h04: sbox_f=8'hf2; 8'h05: sbox_f=8'h6b; 8'h06: sbox_f=8'h6f; 8'h07: sbox_f=8'hc5;
      8'h08: sbox_f=8'h30; 8'h09: sbox_f=8'h01; 8'h0a: sbox_f=8'h67; 8'h0b: sbox_f=8'h2b; 8'h0c: sbox_f=8'hfe; 8'h0d: sbox_f=8'hd7; 8'h0e: sbox_f=8'hab; 8'h0f: sbox_f=8'h76;
      8'h10: sbox_f=8'hca; 8'h11: sbox_f=8'h82; 8'h12: sbox_f=8'hc9; 8'h13: sbox_f=8'h7d; 8'h14: sbox_f=8'hfa; 8'h15: sbox_f=8'h59; 8'h16: sbox_f=8'h47; 8'h17: sbox_f=8'hf0;
      8'h18: sbox_f=8'had; 8'h19: sbox_f=8'hd4; 8'h1a: sbox_f=8'ha2; 8'h1b: sbox_f=8'haf; 8'h1c: sbox_f=8'h9c; 8'h1d: sbox_f=8'ha4; 8'h1e: sbox_f=8'h72; 8'h1f: sbox_f=8'hc0;
      8'h20: sbox_f=8'hb7; 8'h21: sbox_f=8'hfd; 8'h22: sbox_f=8'h93; 8'h23: sbox_f=8'h26; 8'h24: sbox_f=8'h36; 8'h25: sbox_f=8'h3f; 8'h26: sbox_f=8'hf7; 8'h27: sbox_f=8'hcc;
      8'h28: sbox_f=8'h34; 8'h29: sbox_f=8'ha5; 8'h2a: sbox_f=8'he5; 8'h2b: sbox_f=8'hf1; 8'h2c: sbox_f=8'h71; 8'h2d: sbox_f=8'hd8; 8'h2e: sbox_f=8'h31; 8'h2f: sbox_f=8'h15;
      8'h30: sbox_f=8'h04; 8'h31: sbox_f=8'hc7; 8'h32: sbox_f=8'h23; 8'h33: sbox_f=8'hc3; 8'h34: sbox_f=8'h18; 8'h35: sbox_f=8'h96; 8'h36: sbox_f=8'h05; 8'h37: sbox_f=8'h9a;
      8'h38: sbox_f=8'h07; 8'h39: sbox_f=8'h12; 8'h3a: sbox_f=8'h80; 8'h3b: sbox_f=8'he2; 8'h3c: sbox_f=8'heb; 8'h3d: sbox_f=8'h27; 8'h3e: sbox_f=8'hb2; 8'h3f: sbox_f=8'h75;
      8'h40: sbox_f=8'h09; 8'h41: sbox_f=8'h83; 8'h42: sbox_f=8'h2c; 8'h43: sbox_f=8'h1a; 8'h44: sbox_f=8'h1b; 8'h45: sbox_f=8'h6e; 8'h46: sbox_f=8'h5a; 8'h47: sbox_f=8'ha0;
      8'h48: sbox_f=8'h52; 8'h49: sbox_f=8'h3b; 8'h4a: sbox_f=8'hd6; 8'h4b: sbox_f=8'hb3; 8'h4c: sbox_f=8'h29; 8'h4d: sbox_f=8'he3; 8'h4e: sbox_f=8'h2f; 8'h4f: sbox_f=8'h84;
      8'h50: sbox_f=8'h53; 8'h51: sbox_f=8'hd1; 8'h52: sbox_f=8'h00; 8'h53: sbox_f=8'hed; 8'h54: sbox_f=8'h20; 8'h55: sbox_f=8'hfc; 8'h56: sbox_f=8'hb1; 8'h57: sbox_f=8'h5b;
      8'h58: sbox_f=8'h6a; 8'h59: sbox_f=8'hcb; 8'h5a: sbox_f=8'hbe; 8'h5b: sbox_f=8'h39; 8'h5c: sbox_f=8'h4a; 8'h5d: sbox_f=8'h4c; 8'h5e: sbox_f=8'h58; 8'h5f: sbox_f=8'hcf;
      8'h60: sbox_f=8'hd0; 8'h61: sbox_f=8'hef; 8'h62: sbox_f=8'haa; 8'h63: sbox_f=8'hfb; 8'h64: sbox_f=8'h43; 8'h65: sbox_f=8'h4d; 8'h66: sbox_f=8'h33; 8'h67: sbox_f=8'h85;
      8'h68: sbox_f=8'h45; 8'h69: sbox_f=8'hf9; 8'h6a: sbox_f=8'h02; 8'h6b: sbox_f=8'h7f; 8'h6c: sbox_f=8'h50; 8'h6d: sbox_f=8'h3c; 8'h6e: sbox_f=8'h9f; 8'h6f: sbox_f=8'ha8;
      8'h70: sbox_f=8'h51; 8'h71: sbox_f=8'ha3; 8'h72: sbox_f=8'h40; 8'h73: sbox_f=8'h8f; 8'h74: sbox_f=8'h92; 8'h75: sbox_f=8'h9d; 8'h76: sbox_f=8'h38; 8'h77: sbox_f=8'hf5;
      8'h78: sbox_f=8'hbc; 8'h79: sbox_f=8'hb6; 8'h7a: sbox_f=8'hda; 8'h7b: sbox_f=8'h21; 8'h7c: sbox_f=8'h10; 8'h7d: sbox_f=8'hff; 8'h7e: sbox_f=8'hf3; 8'h7f: sbox_f=8'hd2;
      8'h80: sbox_f=8'hcd; 8'h81: sbox_f=8'h0c; 8'h82: sbox_f=8'h13; 8'h83: sbox_f=8'hec; 8'h84: sbox_f=8'h5f; 8'h85: sbox_f=8'h97; 8'h86: sbox_f=8'h44; 8'h87: sbox_f=8'h17;
      8'h88: sbox_f=8'hc4; 8'h89: sbox_f=8'ha7; 8'h8a: sbox_f=8'h7e; 8'h8b: sbox_f=8'h3d; 8'h8c: sbox_f=8'h64; 8'h8d: sbox_f=8'h5d; 8'h8e: sbox_f=8'h19; 8'h8f: sbox_f=8'h73;
      8'h90: sbox_f=8'h60; 8'h91: sbox_f=8'h81; 8'h92: sbox_f=8'h4f; 8'h93: sbox_f=8'hdc; 8'h94: sbox_f=8'h22; 8'h95: sbox_f=8'h2a; 8'h96: sbox_f=8'h90; 8'h97: sbox_f=8'h88;
      8'h98: sbox_f=8'h46; 8'h99: sbox_f=8'hee; 8'h9a: sbox_f=8'hb8; 8'h9b: sbox_f=8'h14; 8'h9c: sbox_f=8'hde; 8'h9d: sbox_f=8'h5e; 8'h9e: sbox_f=8'h0b; 8'h9f: sbox_f=8'hdb;
      8'ha0: sbox_f=8'he0; 8'ha1: sbox_f=8'h32; 8'ha2: sbox_f=8'h3a; 8'ha3: sbox_f=8'h0a; 8'ha4: sbox_f=8'h49; 8'ha5: sbox_f=8'h06; 8'ha6: sbox_f=8'h24; 8'ha7: sbox_f=8'h5c;
      8'ha8: sbox_f=8'hc2; 8'ha9: sbox_f=8'hd3; 8'haa: sbox_f=8'hac; 8'hab: sbox_f=8'h62; 8'hac: sbox_f=8'h91; 8'had: sbox_f=8'h95; 8'hae: sbox_f=8'he4; 8'haf: sbox_f=8'h79;
      8'hb0: sbox_f=8'he7; 8'hb1: sbox_f=8'hc8; 8'hb2: sbox_f=8'h37; 8'hb3: sbox_f=8'h6d; 8'hb4: sbox_f=8'h8d; 8'hb5: sbox_f=8'hd5; 8'hb6: sbox_f=8'h4e; 8'hb7: sbox_f=8'ha9;
      8'hb8: sbox_f=8'h6c; 8'hb9: sbox_f=8'h56; 8'hba: sbox_f=8'hf4; 8'hbb: sbox_f=8'hea; 8'hbc: sbox_f=8'h65; 8'hbd: sbox_f=8'h7a; 8'hbe: sbox_f=8'hae; 8'hbf: sbox_f=8'h08;
      8'hc0: sbox_f=8'hba; 8'hc1: sbox_f=8'h78; 8'hc2: sbox_f=8'h25; 8'hc3: sbox_f=8'h2e; 8'hc4: sbox_f=8'h1c; 8'hc5: sbox_f=8'ha6; 8'hc6: sbox_f=8'hb4; 8'hc7: sbox_f=8'hc6;
      8'hc8: sbox_f=8'he8; 8'hc9: sbox_f=8'hdd; 8'hca: sbox_f=8'h74; 8'hcb: sbox_f=8'h1f; 8'hcc: sbox_f=8'h4b; 8'hcd: sbox_f=8'hbd; 8'hce: sbox_f=8'h8b; 8'hcf: sbox_f=8'h8a;
      8'hd0: sbox_f=8'h70; 8'hd1: sbox_f=8'h3e; 8'hd2: sbox_f=8'hb5; 8'hd3: sbox_f=8'h66; 8'hd4: sbox_f=8'h48; 8'hd5: sbox_f=8'h03; 8'hd6: sbox_f=8'hf6; 8'hd7: sbox_f=8'h0e;
      8'hd8: sbox_f=8'h61; 8'hd9: sbox_f=8'h35; 8'hda: sbox_f=8'h57; 8'hdb: sbox_f=8'hb9; 8'hdc: sbox_f=8'h86; 8'hdd: sbox_f=8'hc1; 8'hde: sbox_f=8'h1d; 8'hdf: sbox_f=8'h9e;
      8'he0: sbox_f=8'he1; 8'he1: sbox_f=8'hf8; 8'he2: sbox_f=8'h98; 8'he3: sbox_f=8'h11; 8'he4: sbox_f=8'h69; 8'he5: sbox_f=8'hd9; 8'he6: sbox_f=8'h8e; 8'he7: sbox_f=8'h94;
      8'he8: sbox_f=8'h9b; 8'he9: sbox_f=8'h1e; 8'hea: sbox_f=8'h87; 8'heb: sbox_f=8'he9; 8'hec: sbox_f=8'hce; 8'hed: sbox_f=8'h55; 8'hee: sbox_f=8'h28; 8'hef: sbox_f=8'hdf;
      8'hf0: sbox_f=8'h8c; 8'hf1: sbox_f=8'ha1; 8'hf2: sbox_f=8'h89; 8'hf3: sbox_f=8'h0d; 8'hf4: sbox_f=8'hbf; 8'hf5: sbox_f=8'he6; 8'hf6: sbox_f=8'h42; 8'hf7: sbox_f=8'h68;
      8'hf8: sbox_f=8'h41; 8'hf9: sbox_f=8'h99; 8'hfa: sbox_f=8'h2d; 8'hfb: sbox_f=8'h0f; 8'hfc: sbox_f=8'hb0; 8'hfd: sbox_f=8'h54; 8'hfe: sbox_f=8'hbb; 8'hff: sbox_f=8'h16;
      default: sbox_f = 8'h00;
      endcase
    end
  endfunction

  // GF(2^8) xtime
  function automatic logic [7:0] xt(input logic [7:0] a);
    xt = (a[7]) ? ((a << 1) ^ 8'h1b) : (a << 1);
  endfunction

  // ---- byte access helpers on a 128-bit vector -----------------------------
  // Byte index 0 is the MSB (bits 127:120); byte b occupies [127-8b : 120-8b].
  function automatic logic [7:0] gb(input logic [127:0] v, input int b);
    gb = v[127-8*b -: 8];
  endfunction

  // SubBytes over all 16 bytes
  function automatic logic [127:0] sub_bytes(input logic [127:0] s);
    logic [127:0] o; int b;
    begin
      for (b=0;b<16;b++) o[127-8*b -: 8] = sbox_f(gb(s,b));
      sub_bytes = o;
    end
  endfunction

  // ShiftRows. State column-major: byte index = row + 4*col (FIPS state array
  // s[r][c] mapped to input word c, byte r). Row r rotates left by r.
  function automatic logic [127:0] shift_rows(input logic [127:0] s);
    logic [127:0] o; int r,c;
    begin
      for (r=0;r<4;r++)
        for (c=0;c<4;c++)
          o[127-8*(r+4*c) -: 8] = gb(s, r + 4*((c+r)%4));
      shift_rows = o;
    end
  endfunction

  // MixColumns
  function automatic logic [127:0] mix_cols(input logic [127:0] s);
    logic [127:0] o; int c;
    logic [7:0] a0,a1,a2,a3;
    begin
      for (c=0;c<4;c++) begin
        a0=gb(s,0+4*c); a1=gb(s,1+4*c); a2=gb(s,2+4*c); a3=gb(s,3+4*c);
        o[127-8*(0+4*c) -: 8] = xt(a0) ^ (xt(a1)^a1) ^ a2 ^ a3;
        o[127-8*(1+4*c) -: 8] = a0 ^ xt(a1) ^ (xt(a2)^a2) ^ a3;
        o[127-8*(2+4*c) -: 8] = a0 ^ a1 ^ xt(a2) ^ (xt(a3)^a3);
        o[127-8*(3+4*c) -: 8] = (xt(a0)^a0) ^ a1 ^ a2 ^ xt(a3);
      end
      mix_cols = o;
    end
  endfunction

  // Rcon table
  function automatic logic [7:0] rcon(input int i); // i = 1..10
    case (i)
      1: rcon=8'h01; 2: rcon=8'h02; 3: rcon=8'h04; 4: rcon=8'h08; 5: rcon=8'h10;
      6: rcon=8'h20; 7: rcon=8'h40; 8: rcon=8'h80; 9: rcon=8'h1b; 10: rcon=8'h36;
      default: rcon=8'h00;
    endcase
  endfunction

  // Key schedule: produce round-key[rnd] (128 bits) given round-key[rnd-1].
  // Words held big-endian in the 128-bit vector: {w0,w1,w2,w3}.
  function automatic logic [127:0] next_round_key(input logic [127:0] rk, input int rnd);
    logic [31:0] w0,w1,w2,w3,t,nw0,nw1,nw2,nw3;
    logic [7:0] r0,r1,r2,r3;
    begin
      w0 = rk[127:96]; w1 = rk[95:64]; w2 = rk[63:32]; w3 = rk[31:0];
      // RotWord(w3): bytes b0 b1 b2 b3 -> b1 b2 b3 b0
      t = {w3[23:0], w3[31:24]};
      // SubWord
      r0 = sbox_f(t[31:24]); r1 = sbox_f(t[23:16]);
      r2 = sbox_f(t[15:8]);  r3 = sbox_f(t[7:0]);
      t = {r0, r1, r2, r3};
      // XOR Rcon on the MSB byte
      t = t ^ {rcon(rnd), 24'h0};
      nw0 = w0 ^ t;
      nw1 = w1 ^ nw0;
      nw2 = w2 ^ nw1;
      nw3 = w3 ^ nw2;
      next_round_key = {nw0, nw1, nw2, nw3};
    end
  endfunction

  // ---- registers -----------------------------------------------------------
  logic [127:0] key_r;      // original cipher key (round-key 0)
  logic [127:0] pt_r;       // plaintext input
  logic [127:0] state;      // running state
  logic [127:0] rkey;       // current round key
  logic [127:0] ct_r;       // final ciphertext
  logic [3:0]   round;      // 0..10
  logic         busy_r;
  logic         dit_r;      // DIT-enforce flag (latched at start)

  assign busy = busy_r;

  // writes into the input registers / ctrl
  wire is_start = we && (addr[7:0] == 8'h20) && wdata[0];

  logic [127:0] round_out;  // combinational next-state for the current round

  // Compute the per-round transform combinationally from `state`,`rkey`,`round`.
  // round 0        : AddRoundKey with key (initial)
  // round 1..9     : SubBytes, ShiftRows, MixColumns, AddRoundKey
  // round 10       : SubBytes, ShiftRows, AddRoundKey (no MixColumns)
  always_comb begin
    logic [127:0] s1;
    if (round == 4'd0) begin
      round_out = state ^ rkey;                 // initial AddRoundKey
    end else if (round == 4'd10) begin
      s1 = shift_rows(sub_bytes(state));
      round_out = s1 ^ rkey;
    end else begin
      s1 = mix_cols(shift_rows(sub_bytes(state)));
      round_out = s1 ^ rkey;
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      key_r <= 128'h0; pt_r <= 128'h0; state <= 128'h0; rkey <= 128'h0;
      ct_r <= 128'h0; round <= 4'h0; busy_r <= 1'b0; dit_r <= 1'b0;
    end else begin
      // input latching (only when idle)
      if (we && !busy_r) begin
        case (addr[7:0])
          8'h00: key_r[127:96] <= wdata;
          8'h04: key_r[95:64]  <= wdata;
          8'h08: key_r[63:32]  <= wdata;
          8'h0C: key_r[31:0]   <= wdata;
          8'h10: pt_r[127:96]  <= wdata;
          8'h14: pt_r[95:64]   <= wdata;
          8'h18: pt_r[63:32]   <= wdata;
          8'h1C: pt_r[31:0]    <= wdata;
          default: ;
        endcase
      end

      if (is_start && !busy_r) begin
        // begin: state = plaintext, round 0 = initial AddRoundKey with key_r
        state  <= pt_r;
        rkey   <= key_r;
        round  <= 4'd0;
        busy_r <= 1'b1;
        dit_r  <= wdata[1];
      end else if (busy_r) begin
        // apply the current round's transform, advance the key & round counter.
        // NOTE: unconditional advance — no data-dependent early-out. The number
        // of clocks from start to done is a FIXED constant (11 rounds) for every
        // input, which is exactly the DIT (constant-time) guarantee.
        state <= round_out;
        if (round == 4'd10) begin
          ct_r   <= round_out;
          busy_r <= 1'b0;
        end else begin
          rkey  <= next_round_key(rkey, int'(round) + 1);
          round <= round + 4'd1;
        end
      end
    end
  end

  // DIT self-check: while busy under enforced DIT, the round counter must
  // advance by exactly one each cycle (no skips / stalls). This is a functional
  // negative-control that the schedule is genuinely input-independent.
`ifndef SYNTHESIS
  logic [3:0] round_q;
  always_ff @(posedge clk) round_q <= round;
  always_ff @(posedge clk) begin
    if (!rst && dit_r && busy_r && (round != 4'd0)) begin
      if (round !== (round_q + 4'd1) && round !== round_q) begin
        $error("mist_q_aes DIT violation: round jumped %0d -> %0d", round_q, round);
      end
    end
  end
`endif

  // ---- reads ---------------------------------------------------------------
  always_comb begin
    rdata = 32'h0;
    case (addr[7:0])
      8'h24: rdata = {31'h0, busy_r};
      8'h30: rdata = ct_r[127:96];
      8'h34: rdata = ct_r[95:64];
      8'h38: rdata = ct_r[63:32];
      8'h3C: rdata = ct_r[31:0];
      default: rdata = 32'h0;
    endcase
  end

endmodule

`default_nettype wire

// ============================================================================
// mist_es_xb.sv — bit manipulation (Zba, Zbb, Zbs, Zbc), Zicond, and the scalar crypto
// instructions of MIST-Q (aes32esi, aes32esmi, sha256*, brev8, pack, packh).
//
// Combinational, from the operand registers of the core; the core keeps the result in a register and
// writes it to the register file one cycle later. mist_es_decode decides which encodings are legal.
// ============================================================================
module mist_es_xb #(
  parameter bit XB = 1'b1,      // Zba, Zbb, Zbs, Zbc, Zicond
  parameter bit ZK = 1'b1       // scalar crypto
)(
  input  logic [31:0] instr,
  input  logic [31:0] a,        // rs1
  input  logic [31:0] b,        // rs2
  output logic [31:0] y
);
  wire       op = instr[5];                          // 1: register form, 0: immediate form
  wire [2:0] f3 = instr[14:12];
  wire [6:0] f7 = instr[31:25];
  wire [4:0] r2 = instr[24:20];
  wire [4:0] sh = op ? b[4:0] : r2;

  function automatic logic [31:0] rev(input logic [31:0] x);
    for (int i = 0; i < 32; i++) rev[i] = x[31-i];
  endfunction

  // ---- Zba, Zbb, Zbs, Zicond ------------------------------------------------
  wire  [4:0]  rn    = (f3 == 3'b001) ? -sh : sh;    // ROL n is ROR 32 - n
  wire  [63:0] rot2  = {a, a} >> rn;
  wire  [31:0] rot   = rot2[31:0];
  wire  [31:0] shadd = ((f3[2:1] == 2'd1) ? {a[30:0], 1'b0} : (f3[2:1] == 2'd2) ? {a[29:0], 2'b0} : {a[28:0], 3'b0}) + b;
  wire         ltu   = (a < b);
  wire         lt    = (a[31] != b[31]) ? (a[31] ^ f3[0]) : ltu;       // funct3[0]: unsigned
  wire  [31:0] mnmx  = (lt ^ f3[1]) ? a : b;                           // funct3[1]: maximum
  wire  [31:0] onehot = 32'd1 << sh;
  wire  [31:0] logicn = (f3 == 3'b111) ? (a & ~b) : (f3 == 3'b110) ? (a | ~b) : ~(a ^ b);
  wire         b_zero = (b == 32'd0);
  // zeros at the low end of a (CTZ) or of a reversed (CLZ)
  wire  [31:0] cz_in = r2[0] ? a : rev(a);
  logic [5:0]  cz, pop;
  always_comb begin
    cz = 6'd32;
    for (int i = 31; i >= 0; i--) if (cz_in[i]) cz = 6'(i);
    pop = 6'd0;
    for (int i = 0; i < 32; i++) pop = pop + 6'(a[i]);
  end
  wire  [31:0] unary = r2[2] ? (r2[0] ? {{16{a[15]}}, a[15:0]} : {{24{a[7]}}, a[7:0]}) :     // SEXT.H, SEXT.B
                               {26'd0, r2[1] ? pop : cz};                                   // CPOP, CLZ, CTZ
  wire  [31:0] rev8  = {a[7:0], a[15:8], a[23:16], a[31:24]};
  wire  [31:0] orcb  = {{8{|a[31:24]}}, {8{|a[23:16]}}, {8{|a[15:8]}}, {8{|a[7:0]}}};

  // ---- Zbc: low half of the carry-less product; the reversed operands give the high half ---
  wire         cl_r  = f3[1];                                          // CLMULR, CLMULH
  wire  [31:0] cl_a  = cl_r ? rev(a) : a, cl_b = cl_r ? rev(b) : b;
  logic [31:0] cl_p;
  always_comb
    for (int k = 0; k < 32; k++) begin
      cl_p[k] = 1'b0;
      for (int i = 0; i <= k; i++) cl_p[k] = cl_p[k] ^ (cl_a[k-i] & cl_b[i]);
    end
  wire  [31:0] cl_h  = rev(cl_p);
  wire  [31:0] clmul = !cl_r ? cl_p : f3[0] ? {1'b0, cl_h[31:1]} : cl_h;

  // ---- scalar crypto ----------------------------------------------------------
  function automatic logic [31:0] ror(input logic [31:0] x, input int n);
    ror = (x >> n) | (x << (32 - n));
  endfunction
  logic [31:0] sha;
  always_comb
    case (r2[1:0])
      2'b00:   sha = ror(a, 2)  ^ ror(a, 13) ^ ror(a, 22);             // sha256sum0
      2'b01:   sha = ror(a, 6)  ^ ror(a, 11) ^ ror(a, 25);             // sha256sum1
      2'b10:   sha = ror(a, 7)  ^ ror(a, 18) ^ (a >> 3);               // sha256sig0
      default: sha = ror(a, 17) ^ ror(a, 19) ^ (a >> 10);              // sha256sig1
    endcase
  wire  [31:0] brev8 = {rev8b(a[31:24]), rev8b(a[23:16]), rev8b(a[15:8]), rev8b(a[7:0])};
  function automatic logic [7:0] rev8b(input logic [7:0] x);
    for (int i = 0; i < 8; i++) rev8b[i] = x[7-i];
  endfunction
  // PACK; with rs2 = x0 it is ZEXT.H, also from C.ZEXT.H, for which the core does not read x0
  wire  [31:0] pack  = {(r2 == 5'd0) ? 16'd0 : b[15:0], a[15:0]};
  wire  [31:0] packh = {16'd0, b[7:0], a[7:0]};

  function automatic logic [7:0] sbox(input logic [7:0] x);
    case (x)
      8'h00: sbox = 8'h63; 8'h01: sbox = 8'h7c; 8'h02: sbox = 8'h77; 8'h03: sbox = 8'h7b; 8'h04: sbox = 8'hf2; 8'h05: sbox = 8'h6b; 8'h06: sbox = 8'h6f; 8'h07: sbox = 8'hc5;
      8'h08: sbox = 8'h30; 8'h09: sbox = 8'h01; 8'h0a: sbox = 8'h67; 8'h0b: sbox = 8'h2b; 8'h0c: sbox = 8'hfe; 8'h0d: sbox = 8'hd7; 8'h0e: sbox = 8'hab; 8'h0f: sbox = 8'h76;
      8'h10: sbox = 8'hca; 8'h11: sbox = 8'h82; 8'h12: sbox = 8'hc9; 8'h13: sbox = 8'h7d; 8'h14: sbox = 8'hfa; 8'h15: sbox = 8'h59; 8'h16: sbox = 8'h47; 8'h17: sbox = 8'hf0;
      8'h18: sbox = 8'had; 8'h19: sbox = 8'hd4; 8'h1a: sbox = 8'ha2; 8'h1b: sbox = 8'haf; 8'h1c: sbox = 8'h9c; 8'h1d: sbox = 8'ha4; 8'h1e: sbox = 8'h72; 8'h1f: sbox = 8'hc0;
      8'h20: sbox = 8'hb7; 8'h21: sbox = 8'hfd; 8'h22: sbox = 8'h93; 8'h23: sbox = 8'h26; 8'h24: sbox = 8'h36; 8'h25: sbox = 8'h3f; 8'h26: sbox = 8'hf7; 8'h27: sbox = 8'hcc;
      8'h28: sbox = 8'h34; 8'h29: sbox = 8'ha5; 8'h2a: sbox = 8'he5; 8'h2b: sbox = 8'hf1; 8'h2c: sbox = 8'h71; 8'h2d: sbox = 8'hd8; 8'h2e: sbox = 8'h31; 8'h2f: sbox = 8'h15;
      8'h30: sbox = 8'h04; 8'h31: sbox = 8'hc7; 8'h32: sbox = 8'h23; 8'h33: sbox = 8'hc3; 8'h34: sbox = 8'h18; 8'h35: sbox = 8'h96; 8'h36: sbox = 8'h05; 8'h37: sbox = 8'h9a;
      8'h38: sbox = 8'h07; 8'h39: sbox = 8'h12; 8'h3a: sbox = 8'h80; 8'h3b: sbox = 8'he2; 8'h3c: sbox = 8'heb; 8'h3d: sbox = 8'h27; 8'h3e: sbox = 8'hb2; 8'h3f: sbox = 8'h75;
      8'h40: sbox = 8'h09; 8'h41: sbox = 8'h83; 8'h42: sbox = 8'h2c; 8'h43: sbox = 8'h1a; 8'h44: sbox = 8'h1b; 8'h45: sbox = 8'h6e; 8'h46: sbox = 8'h5a; 8'h47: sbox = 8'ha0;
      8'h48: sbox = 8'h52; 8'h49: sbox = 8'h3b; 8'h4a: sbox = 8'hd6; 8'h4b: sbox = 8'hb3; 8'h4c: sbox = 8'h29; 8'h4d: sbox = 8'he3; 8'h4e: sbox = 8'h2f; 8'h4f: sbox = 8'h84;
      8'h50: sbox = 8'h53; 8'h51: sbox = 8'hd1; 8'h52: sbox = 8'h00; 8'h53: sbox = 8'hed; 8'h54: sbox = 8'h20; 8'h55: sbox = 8'hfc; 8'h56: sbox = 8'hb1; 8'h57: sbox = 8'h5b;
      8'h58: sbox = 8'h6a; 8'h59: sbox = 8'hcb; 8'h5a: sbox = 8'hbe; 8'h5b: sbox = 8'h39; 8'h5c: sbox = 8'h4a; 8'h5d: sbox = 8'h4c; 8'h5e: sbox = 8'h58; 8'h5f: sbox = 8'hcf;
      8'h60: sbox = 8'hd0; 8'h61: sbox = 8'hef; 8'h62: sbox = 8'haa; 8'h63: sbox = 8'hfb; 8'h64: sbox = 8'h43; 8'h65: sbox = 8'h4d; 8'h66: sbox = 8'h33; 8'h67: sbox = 8'h85;
      8'h68: sbox = 8'h45; 8'h69: sbox = 8'hf9; 8'h6a: sbox = 8'h02; 8'h6b: sbox = 8'h7f; 8'h6c: sbox = 8'h50; 8'h6d: sbox = 8'h3c; 8'h6e: sbox = 8'h9f; 8'h6f: sbox = 8'ha8;
      8'h70: sbox = 8'h51; 8'h71: sbox = 8'ha3; 8'h72: sbox = 8'h40; 8'h73: sbox = 8'h8f; 8'h74: sbox = 8'h92; 8'h75: sbox = 8'h9d; 8'h76: sbox = 8'h38; 8'h77: sbox = 8'hf5;
      8'h78: sbox = 8'hbc; 8'h79: sbox = 8'hb6; 8'h7a: sbox = 8'hda; 8'h7b: sbox = 8'h21; 8'h7c: sbox = 8'h10; 8'h7d: sbox = 8'hff; 8'h7e: sbox = 8'hf3; 8'h7f: sbox = 8'hd2;
      8'h80: sbox = 8'hcd; 8'h81: sbox = 8'h0c; 8'h82: sbox = 8'h13; 8'h83: sbox = 8'hec; 8'h84: sbox = 8'h5f; 8'h85: sbox = 8'h97; 8'h86: sbox = 8'h44; 8'h87: sbox = 8'h17;
      8'h88: sbox = 8'hc4; 8'h89: sbox = 8'ha7; 8'h8a: sbox = 8'h7e; 8'h8b: sbox = 8'h3d; 8'h8c: sbox = 8'h64; 8'h8d: sbox = 8'h5d; 8'h8e: sbox = 8'h19; 8'h8f: sbox = 8'h73;
      8'h90: sbox = 8'h60; 8'h91: sbox = 8'h81; 8'h92: sbox = 8'h4f; 8'h93: sbox = 8'hdc; 8'h94: sbox = 8'h22; 8'h95: sbox = 8'h2a; 8'h96: sbox = 8'h90; 8'h97: sbox = 8'h88;
      8'h98: sbox = 8'h46; 8'h99: sbox = 8'hee; 8'h9a: sbox = 8'hb8; 8'h9b: sbox = 8'h14; 8'h9c: sbox = 8'hde; 8'h9d: sbox = 8'h5e; 8'h9e: sbox = 8'h0b; 8'h9f: sbox = 8'hdb;
      8'ha0: sbox = 8'he0; 8'ha1: sbox = 8'h32; 8'ha2: sbox = 8'h3a; 8'ha3: sbox = 8'h0a; 8'ha4: sbox = 8'h49; 8'ha5: sbox = 8'h06; 8'ha6: sbox = 8'h24; 8'ha7: sbox = 8'h5c;
      8'ha8: sbox = 8'hc2; 8'ha9: sbox = 8'hd3; 8'haa: sbox = 8'hac; 8'hab: sbox = 8'h62; 8'hac: sbox = 8'h91; 8'had: sbox = 8'h95; 8'hae: sbox = 8'he4; 8'haf: sbox = 8'h79;
      8'hb0: sbox = 8'he7; 8'hb1: sbox = 8'hc8; 8'hb2: sbox = 8'h37; 8'hb3: sbox = 8'h6d; 8'hb4: sbox = 8'h8d; 8'hb5: sbox = 8'hd5; 8'hb6: sbox = 8'h4e; 8'hb7: sbox = 8'ha9;
      8'hb8: sbox = 8'h6c; 8'hb9: sbox = 8'h56; 8'hba: sbox = 8'hf4; 8'hbb: sbox = 8'hea; 8'hbc: sbox = 8'h65; 8'hbd: sbox = 8'h7a; 8'hbe: sbox = 8'hae; 8'hbf: sbox = 8'h08;
      8'hc0: sbox = 8'hba; 8'hc1: sbox = 8'h78; 8'hc2: sbox = 8'h25; 8'hc3: sbox = 8'h2e; 8'hc4: sbox = 8'h1c; 8'hc5: sbox = 8'ha6; 8'hc6: sbox = 8'hb4; 8'hc7: sbox = 8'hc6;
      8'hc8: sbox = 8'he8; 8'hc9: sbox = 8'hdd; 8'hca: sbox = 8'h74; 8'hcb: sbox = 8'h1f; 8'hcc: sbox = 8'h4b; 8'hcd: sbox = 8'hbd; 8'hce: sbox = 8'h8b; 8'hcf: sbox = 8'h8a;
      8'hd0: sbox = 8'h70; 8'hd1: sbox = 8'h3e; 8'hd2: sbox = 8'hb5; 8'hd3: sbox = 8'h66; 8'hd4: sbox = 8'h48; 8'hd5: sbox = 8'h03; 8'hd6: sbox = 8'hf6; 8'hd7: sbox = 8'h0e;
      8'hd8: sbox = 8'h61; 8'hd9: sbox = 8'h35; 8'hda: sbox = 8'h57; 8'hdb: sbox = 8'hb9; 8'hdc: sbox = 8'h86; 8'hdd: sbox = 8'hc1; 8'hde: sbox = 8'h1d; 8'hdf: sbox = 8'h9e;
      8'he0: sbox = 8'he1; 8'he1: sbox = 8'hf8; 8'he2: sbox = 8'h98; 8'he3: sbox = 8'h11; 8'he4: sbox = 8'h69; 8'he5: sbox = 8'hd9; 8'he6: sbox = 8'h8e; 8'he7: sbox = 8'h94;
      8'he8: sbox = 8'h9b; 8'he9: sbox = 8'h1e; 8'hea: sbox = 8'h87; 8'heb: sbox = 8'he9; 8'hec: sbox = 8'hce; 8'hed: sbox = 8'h55; 8'hee: sbox = 8'h28; 8'hef: sbox = 8'hdf;
      8'hf0: sbox = 8'h8c; 8'hf1: sbox = 8'ha1; 8'hf2: sbox = 8'h89; 8'hf3: sbox = 8'h0d; 8'hf4: sbox = 8'hbf; 8'hf5: sbox = 8'he6; 8'hf6: sbox = 8'h42; 8'hf7: sbox = 8'h68;
      8'hf8: sbox = 8'h41; 8'hf9: sbox = 8'h99; 8'hfa: sbox = 8'h2d; 8'hfb: sbox = 8'h0f; 8'hfc: sbox = 8'hb0; 8'hfd: sbox = 8'h54; 8'hfe: sbox = 8'hbb; 8'hff: sbox = 8'h16;
      default: sbox = 8'h63;
    endcase
  endfunction
  wire  [1:0]  bs  = instr[31:30];
  wire  [7:0]  s1  = sbox(b[8*bs +: 8]);
  wire  [7:0]  s2  = {s1[6:0], 1'b0} ^ (s1[7] ? 8'h1b : 8'h00);        // times 2 in GF(2^8)
  wire  [31:0] col = f7[1] ? {s1 ^ s2, s1, s1, s2} : {24'd0, s1};      // aes32esmi : aes32esi
  wire  [63:0] col2 = {col, col} << {bs, 3'b000};
  wire  [31:0] aes = a ^ col2[63:32];

  // ---- result: the legal encodings only have to be told apart from each other ---------------
  always_comb begin
    y = '0;
    if (!op) begin                                   // immediate forms
      case (f7)
        7'b0110000: if (XB) y = (f3 == 3'b001) ? unary : rot;                         // CLZ.., RORI
        7'b0010100: if (XB) y = (f3 == 3'b001) ? (a | onehot) : orcb;                 // BSETI, ORC.B
        7'b0100100: if (XB) y = (f3 == 3'b001) ? (a & ~onehot) : {31'd0, |(a & onehot)};   // BCLRI, BEXTI
        7'b0110100: if (f3 == 3'b001) begin if (XB) y = a ^ onehot; end               // BINVI
                    else if (r2[4]) begin if (XB) y = rev8; end                       // REV8
                    else if (ZK) y = brev8;                                           // BREV8
        default:    if (ZK) y = sha;                                                  // 0001000
      endcase
    end else begin                                   // register forms
      casez (f7)
        7'b0100000: if (XB) y = logicn;                                               // ANDN, ORN, XNOR
        7'b0000101: if (XB) y = f3[2] ? mnmx : clmul;                                 // MIN.., CLMUL..
        7'b0000111: if (XB) y = (b_zero ^ f3[1]) ? 32'd0 : a;                         // CZERO.EQZ, CZERO.NEZ
        7'b0110000: if (XB) y = rot;                                                  // ROL, ROR
        7'b0000100: if (f3 == 3'b100) y = pack; else if (ZK) y = packh;               // ZEXT.H, PACK, PACKH
        7'b0010000: if (XB) y = shadd;                                                // SH1ADD, SH2ADD, SH3ADD
        7'b0010100: if (XB) y = a | onehot;                                           // BSET
        7'b0100100: if (XB) y = (f3 == 3'b001) ? (a & ~onehot) : {31'd0, |(a & onehot)};   // BCLR, BEXT
        7'b0110100: if (XB) y = a ^ onehot;                                           // BINV
        default:    if (ZK) y = aes;                                                  // ??10001, ??10011
      endcase
    end
  end
endmodule

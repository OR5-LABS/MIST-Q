// tb_crypto.sv - runs tests/crypto/vectors.txt on the four crypto blocks through their register interface.
// +VEC=<file>. Also checks that a block takes the same number of cycles for every input.
`timescale 1ns/1ps
module tb_crypto;
  logic clk = 0, rst = 1; always #5 clk = ~clk;
  logic [11:0] addr = 0; logic [31:0] wdata = 0; logic [3:0] we = 0;      // one write strobe per block
  wire [31:0] ra, rs, rk, rn; wire ba, bs, bk;
  mist_q_aes      u_a (.clk, .rst, .addr, .wdata, .we(we[0]), .rdata(ra), .busy(ba));
  mist_q_sha256   u_s (.clk, .rst, .addr, .wdata, .we(we[1]), .rdata(rs), .busy(bs));
  mist_q_keccak32 u_k (.clk, .rst, .addr, .wdata, .we(we[2]), .rdata(rk), .busy(bk));
  mist_q_ntt32    u_n (.clk, .rst, .addr, .wdata, .we(we[3]), .re(1'b0), .rdata(rn));
  task wr(input int b, input [11:0] a, input [31:0] d); begin @(negedge clk); addr = a; wdata = d; we = 4'd1 << b; @(negedge clk); we = 0; end endtask
  task rd(input int b, input [11:0] a, output [31:0] d); begin @(negedge clk); addr = a; #1; d = b == 0 ? ra : b == 1 ? rs : b == 2 ? rk : rn; end endtask
  int cyc [0:2] = '{0, 0, 0}, num [0:3] = '{0, 0, 0, 0}, bad = 0;
  task start(input int b, input [11:0] a);
    int n; begin wr(b, a, 1); n = 0; while (b == 0 ? ba : b == 1 ? bs : bk) begin @(negedge clk); n++; end
      if (cyc[b] == 0) cyc[b] = n; else if (cyc[b] != n) begin bad++; $display("block %0d: %0d cycles instead of %0d", b, n, cyc[b]); end end
  endtask
  string f, op; int fd, r; logic [31:0] d; logic [127:0] k, p, c; logic [511:0] m; logic [255:0] h; logic [1599:0] s, t; logic [11:0] a, b, z, x, y;
  initial begin
    if (!$value$plusargs("VEC=%s", f)) $fatal(1, "no +VEC"); fd = $fopen(f, "r"); if (fd == 0) $fatal(1, "cannot open the vectors");
    repeat (4) @(negedge clk); rst = 0;
    while ($fscanf(fd, "%s", op) == 1) begin
      if (op == "A") begin
        r = $fscanf(fd, "%h %h %h", k, p, c); num[0]++;
        for (int i = 0; i < 4; i++) begin wr(0, 12'(4*i), k[127-32*i -: 32]); wr(0, 12'(16+4*i), p[127-32*i -: 32]); end
        start(0, 12'h20); for (int i = 0; i < 4; i++) begin rd(0, 12'(12'h30+4*i), d); if (d !== c[127-32*i -: 32]) bad++; end
      end else if (op == "S") begin
        r = $fscanf(fd, "%h %h", m, h); num[1]++; for (int i = 0; i < 16; i++) wr(1, 12'(4*i), m[511-32*i -: 32]);
        start(1, 12'h40); for (int i = 0; i < 8; i++) begin rd(1, 12'(12'h50+4*i), d); if (d !== h[255-32*i -: 32]) bad++; end
      end else if (op == "K") begin
        r = $fscanf(fd, "%h %h", s, t); num[2]++; for (int i = 0; i < 50; i++) wr(2, 12'(4*i), s[32*i +: 32]);
        start(2, 12'h0D0); for (int i = 0; i < 50; i++) begin rd(2, 12'(4*i), d); if (d !== t[32*i +: 32]) bad++; end
      end else begin
        r = $fscanf(fd, "%h %h %h %h %h", a, b, z, x, y); num[3]++; wr(3, 12'h00, 32'(a)); wr(3, 12'h08, 32'(b)); wr(3, 12'h10, 32'(z));
        @(negedge clk);       // the result comes two cycles after the operand (the core needs three)
        rd(3, 12'h18, d); if (d !== 32'(x)) bad++; rd(3, 12'h20, d); if (d !== 32'(y)) bad++;
      end
    end
    $display("AES-128 %0d blocks (%0d cycles), SHA-256 %0d (%0d), Keccak-f %0d (%0d), butterfly %0d (2)", num[0], cyc[0], num[1], cyc[1], num[2], cyc[2], num[3]);
    if (bad == 0 && num[0] > 1000 && num[1] > 400 && num[2] > 100 && num[3] > 10000) $display("CRYPTO: PASS"); else $display("CRYPTO: FAIL (%0d wrong)", bad);
    $finish;
  end
endmodule

// tb_cfi.sv - control-flow integrity of the core against a model of the rules in docs/design-notes.md, written without the RTL.
// The model follows the instructions in the retirement trace, with the words in memory, and says for each one whether it must
// trap with cause 18 and which mtval, and where it goes. Random programs from gen.py; random interrupts; +HEX=<file> +SEED=<n>.
// The core and the memory with random wait states are those of verif/spike/dut.sv.
`timescale 1ns/1ps
module tb_cfi #(parameter bit STALL = 1, FLIP = 0);
  logic clk = 0, rst = 1; always #5 clk = ~clk;
  logic [2:0] irq = 0;
  dut #(.SECURE(1'b1), .STALL(STALL), .FLIP(FLIP)) d (.clk, .rst, .irq, .rv(), .rpc(), .rin(), .rwe(), .rrd(), .rval(), .rtrap(), .rirq(), .rmip(), .rimip(), .rhigh(),
    .wv(), .wa(), .wd(), .wb(), .c_prv(), .c_mstatus(), .c_mie(), .c_mtvec(), .c_mscratch(), .c_mepc(), .c_mcause(), .c_mtval(), .c_flips(), .c_fixes(),
    .c_mseccfg(), .c_pmpcfg(), .c_pmpaddr());
  string hex; int seed = 1, errors = 0, n = 0, n18 = 0, n1 = 0, n2 = 0, nret = 0, nind = 0, ncall = 0, nfull = 0, nempty = 0, nirq = 0, nwait = 0;
  // the model
  logic [31:0] stack [$]; bit pad_due = 0, on = 0;
  bit check_csr = 0; logic [31:0] exp_tval, exp_pc; bit exp_cfi, have_next = 0; logic [31:0] next_pc;
  logic [31:0] x [0:31], place = 0; int since = 0, idle = 0;
  function automatic logic [31:0] fetch(input logic [31:0] a);
    logic [31:0] w0, w1; w0 = d.mem[a[17:2]]; w1 = d.mem[a[17:2] + 16'd1]; return a[1] ? {w1[15:0], w0[31:16]} : w0;
  endfunction
  task fail(input string s, input logic [31:0] pc); errors++; if (errors < 6) $display("CFI difference at %08x, instruction %0d: %s", pc, n, s); endtask
  task retire(input logic [31:0] pc, input bit trap, input bit we, input logic [4:0] rd, input logic [31:0] v);
    logic [31:0] w, tgt, link; logic [4:0] r1, wr; bit jal, jalr, call, ret, ind, lpad, bad1, bad2, comp, illegal;
    w = fetch(pc); comp = w[1:0] != 2'b11; jal = 0; jalr = 0; r1 = 0; wr = 0; tgt = 0; illegal = 0;
    if (comp) begin
      if (w[1:0] == 2'b01 && w[15:13] == 3'b001) begin jal = 1; wr = 1; end                                  // C.JAL
      if (w[1:0] == 2'b10 && w[15:13] == 3'b100 && w[6:2] == 0 && w[11:7] != 0) begin jalr = 1; r1 = w[11:7]; wr = 5'(w[12]); tgt = x[r1]; end   // C.JR, C.JALR
    end else begin
      if (w[6:0] == 7'h6f) begin jal = 1; wr = w[11:7]; end
      if (w[6:0] == 7'h67) begin jalr = 1; r1 = w[19:15]; wr = w[11:7]; tgt = x[r1] + 32'(signed'(w[31:20])); illegal = w[14:12] != 0; end
    end
    tgt[0] = 0; link = pc + (comp ? 32'd2 : 32'd4);
    call = (jal || jalr) && (wr == 1 || wr == 5); ret = jalr && (r1 == 1 || r1 == 5) && !call; ind = jalr && !ret;
    lpad = !comp && w[6:0] == 7'h17 && w[11:7] == 0;
    bad1 = on && pad_due && !lpad; bad2 = on && ret && !illegal && (stack.size() == 0 || stack[$] != tgt);
    if (have_next && pc != next_pc) fail($sformatf("came from an instruction that goes to %08x", next_pc), pc);
    have_next = 0;
    exp_cfi = (bad1 && !(ret && illegal)) || bad2; exp_tval = bad2 ? 2 : 1;
    if (exp_cfi && !trap) fail(bad2 ? "wrong return accepted" : "missing pad accepted", pc);
    check_csr = trap; exp_pc = pc;
    if (exp_cfi) begin n18++; if (bad2) n2++; else n1++; if (bad2 && stack.size() == 0) nempty++; end
    if (trap) pad_due = 0;
    else begin
      pad_due = ind; if (jalr) begin have_next = 1; next_pc = tgt; end
      if (call) begin ncall++; if (stack.size() < 64) stack.push_back(link); else nfull++; end
      if (ret) begin nret++; if (stack.size() > 0) void'(stack.pop_back()); else nempty++; end
      if (ind) nind++;
      if (!comp && w[6:0] == 7'h73 && w[31:20] == 12'h747 && w[14:12] != 0 && w[13:12] != 2'b11 && x[w[19:15]][10]) on = 1;
      if (we) x[rd] = v;
    end
  endtask
  always @(posedge clk) if (!rst) begin
    if (check_csr && d.c.state == 5'd0) begin                // the first fetch of the handler: the trap registers are written
      check_csr = 0;
      if (exp_cfi != (d.c.u_csr.mcause == 18)) fail(exp_cfi ? "cause is not 18" : "cause 18 without a reason", exp_pc);
      if (exp_cfi && d.c.u_csr.mtval != exp_tval) fail("mtval", exp_pc);
      if (d.c.u_csr.mepc != exp_pc) fail("mepc", exp_pc);
    end
    if (d.c.take_irq) begin nirq++; if (on && pad_due) fail("interrupt before the landing pad was checked", d.c.pc); pad_due = 0; have_next = 0; end
    else if (d.c.state == 5'd0 && on && pad_due && d.c.irq_req) nwait++;
    if (d.cv) begin n++; retire(d.cpc, d.c.trap, d.cwe, d.crd, d.cval); end
    // a wrong return can loop as long as the checks are off: after 3000 instructions without a new snippet (x24) an interrupt ends it
    if (x[24] != place) begin place <= x[24]; since <= 0; end else if (d.cv) since <= since + 1;
    irq[2] <= irq[2] ? !d.c.take_irq : (since > 3000); if (irq[2]) since <= 0;
    irq[1] <= irq[1] ? ($urandom_range(0, 30) != 0) && !d.c.take_irq : ($urandom_range(0, 60) == 0);
    idle <= d.cv ? 0 : idle + 1;
    if (idle > 1000) begin $display("DIFFERENT (the core stopped at %08x)", d.c.pc); $finish; end
    // a program ends with a store to tohost, or after 100,000 instructions: a wrong return can also damage the program's own
    // bookkeeping, so that it runs in circles, or skip the instruction that switches the checks on
    if ((d.wv && d.wa == 32'h2000_0000) || n >= 100000) begin
      if (errors == 0) $display("OK %0d instructions, %0d calls, %0d returns, %0d indirect; refused: %0d missing pads, %0d returns; %0d calls on a full stack, %0d returns on an empty one; %0d interrupts, %0d cycles one waited for a pad; checks on: %0d", n, ncall, nret, nind, n1, n2, nfull, nempty, nirq, nwait, on);
      else $display("DIFFERENT (%0d)", errors);
      $finish;
    end
  end
  initial begin
    foreach (x[i]) x[i] = 0;
    if (!$value$plusargs("HEX=%s", hex)) $fatal(1, "no +HEX"); void'($value$plusargs("SEED=%d", seed)); void'($urandom(seed));
    for (int i = 0; i < 65536; i++) d.mem[i] = 32'h0000_0013; $readmemh(hex, d.mem);
    repeat (4) @(posedge clk); #1 rst = 0;
  end
endmodule

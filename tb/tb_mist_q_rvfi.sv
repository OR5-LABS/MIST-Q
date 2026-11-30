// ============================================================================
// tb_mist_q_rvfi.sv — self-checking RVFI (RISC-V Formal Interface) testbench
// for MIST-Q (SECURE-configuration core with PQC block).
//
// Compile with -DRISCV_FORMAL so the core's RVFI retirement port exists, then
// run the smoke program (+IMEM=<hex>).  The testbench reaches into
// dut.u_core.rvfi_* and checks the core riscv-formal invariants on a real run:
//   (a) rvfi_order increases by exactly 1 on every rvfi_valid.
//   (b) rvfi_rd_addr==0  =>  rvfi_rd_wdata==0.
//   (c) PC continuity: rvfi_pc_wdata[n] == rvfi_pc_rdata[n+1] (also across traps).
//   (d) rvfi_insn is defined, and for a 32-bit instruction at a word-aligned PC it
//       equals the word actually stored in instruction memory at that PC
//       (compressed instructions are reported expanded, so they are not compared).
// +NEG=1 is a negative control: it skips one rvfi_order tick, so check (a) MUST
// fire and the run MUST report RVFI: FAIL.
// Reports RVFI: PASS / RVFI: FAIL.
// ============================================================================
`timescale 1ns/1ps

module tb_mist_q_rvfi;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  logic rst;

  logic [31:0] tohost;
  logic        tohost_we;
  logic        retire_valid, retire_rd_we;
  logic [31:0] retire_pc, retire_instr, retire_rd_val;
  logic [4:0]  retire_rd;

  mist_q_soc dut (
    .clk(clk), .rst(rst),
    .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val)
  );

  string  imem_file;
  integer i, errors = 0, checked = 0, neg = 0;

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin
      $display("FATAL: no +IMEM=<file> given"); $finish;
    end
    if ($value$plusargs("NEG=%d", neg)) $display("[RVFI] negative-control mode = %0d", neg);
    for (i = 0; i < 8192; i = i + 1) begin
      dut.imem[i] = 32'h0000_0013;
      dut.dram[i] = 32'h0;
    end
    $display("[RVFI] Loading IMEM from: %s", imem_file);
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  logic [63:0] expect_order = 64'd0;
  logic [31:0] prev_pc_wdata;
  logic        have_prev = 1'b0;

  always @(posedge clk) begin
    if (!rst && dut.u_core.rvfi_valid) begin
      checked = checked + 1;
      // (a) contiguous order
      if (neg != 0 && checked == 8) expect_order = expect_order + 64'd1;  // negative control
      if (dut.u_core.rvfi_order !== expect_order) begin
        $display("[RVFI] FAIL: order=%0d expected=%0d", dut.u_core.rvfi_order, expect_order);
        errors = errors + 1;
      end
      expect_order = dut.u_core.rvfi_order + 64'd1;
      // (c) PC continuity
      if (have_prev && (dut.u_core.rvfi_pc_rdata !== prev_pc_wdata)) begin
        $display("[RVFI] FAIL: pc_rdata=%08x != prev pc_wdata=%08x (order %0d)",
                 dut.u_core.rvfi_pc_rdata, prev_pc_wdata, dut.u_core.rvfi_order);
        errors = errors + 1;
      end
      prev_pc_wdata = dut.u_core.rvfi_pc_wdata;
      have_prev     = 1'b1;
      // (d) instruction word defined and matching instruction memory
      if (^dut.u_core.rvfi_insn === 1'bx) begin
        $display("[RVFI] FAIL: rvfi_insn is X at order %0d", dut.u_core.rvfi_order);
        errors = errors + 1;
      end else if (dut.u_core.rvfi_pc_rdata[1:0] == 2'b00 && dut.u_core.rvfi_pc_rdata < 32'd32768 &&
                   dut.imem[dut.u_core.rvfi_pc_rdata[14:2]][1:0] == 2'b11 &&
                   dut.u_core.rvfi_insn !== dut.imem[dut.u_core.rvfi_pc_rdata[14:2]]) begin
        $display("[RVFI] FAIL: insn=%08x != imem[pc=%08x]=%08x (order %0d)",
                 dut.u_core.rvfi_insn, dut.u_core.rvfi_pc_rdata,
                 dut.imem[dut.u_core.rvfi_pc_rdata[14:2]], dut.u_core.rvfi_order);
        errors = errors + 1;
      end
      // (b) x0 writes carry zero data
      if (dut.u_core.rvfi_rd_addr == 5'd0 && dut.u_core.rvfi_rd_wdata != 32'd0) begin
        $display("[RVFI] FAIL: x0 write with nonzero wdata at order %0d", dut.u_core.rvfi_order);
        errors = errors + 1;
      end
    end
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[RVFI] retires checked=%0d, errors=%0d", checked, errors);
      if (errors == 0 && tohost == 32'd1 && checked > 0) $display("RVFI: PASS");
      else $display("RVFI: FAIL");
      $finish;
    end
    if (cycle > 200000) begin $display("RVFI: FAIL (timeout)"); $finish; end
  end
endmodule

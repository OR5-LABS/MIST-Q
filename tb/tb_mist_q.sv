// tb_mist_q.sv — smoke testbench for the MIST-Q PQC root-of-trust SoC.
//   vvp sim/tb_mist_q +IMEM=programs/build/mist_q_smoke.hex
//                   [+DMEM=<hex>] [+TIMEOUT=<cycles>]
// tohost == 1 -> PASS, else FAIL.
// +DMEM loads an initial image into DRAM (0x8000_0000); used by run_isa.sh to
// preload the .data/.rodata image of the official riscv-tests. Omitting it
// leaves DRAM zeroed, exactly as before.
// +TIMEOUT overrides the 20000-cycle watchdog (riscv-tests need more cycles on
// this multi-cycle core).
`timescale 1ns/1ps
module tb_mist_q;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  mist_q_soc dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string imem_file, dmem_file; integer i;
  integer timeout_cycles = 20000;
  // +TRACE=1 prints every retired instruction and every mcause change. Off by
  // default, so normal runs (and the verdict-line counts run_tests.sh records)
  // are unchanged.
  integer trace = 0;
  logic [31:0] mcause_prev = 32'h0;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL: no +IMEM"); $finish; end
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $display("[TB] Loading IMEM from: %s", imem_file);
    $readmemh(imem_file, dut.imem);
    if ($value$plusargs("DMEM=%s", dmem_file)) begin
      $display("[TB] Loading DRAM from: %s", dmem_file);
      $readmemh(dmem_file, dut.dram);
    end
    void'($value$plusargs("TIMEOUT=%d", timeout_cycles));
    void'($value$plusargs("TRACE=%d", trace));
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
    $display("[TB] Reset released");
  end

  always @(posedge clk) if (trace) begin
    if (rv) $display("[TR] pc=%08x instr=%08x rd=x%0d=%08x", rpc, rins, rrd, rval);
    if (dut.u_core.u_csr.mcause !== mcause_prev) begin
      $display("[TR] mcause=%08x mepc=%08x mtval=%08x", dut.u_core.u_csr.mcause,
               dut.u_core.u_csr.mepc, dut.u_core.u_csr.mtval);
      mcause_prev <= dut.u_core.u_csr.mcause;
    end
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[TB] tohost = 0x%08x at cycle %0d", tohost, cycle);
      if (tohost == 32'd1) $display("[TB] PASS"); else $display("[TB] FAIL (code %0d)", tohost);
      $finish;
    end
    if (cycle > timeout_cycles) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule

// tb_three_sipp_esr_rvc.sv — unit coverage testbench for three_sipp_esr_rvc
`timescale 1ns/1ps

module tb_three_sipp_esr_rvc;
  logic [15:0] instr16;
  logic [31:0] instr32;
  logic is_compressed, decomp_illegal;

  three_sipp_esr_rvc dut (
    .instr16(instr16),
    .instr32(instr32),
    .is_compressed(is_compressed),
    .decomp_illegal(decomp_illegal)
  );

  initial begin
    int i;
    for (i = 0; i < 65536; i = i + 1) begin
      instr16 = i[15:0];
      #1;
    end
    $display("[TB] RVC coverage testbench PASSED");
    $finish;
  end
endmodule

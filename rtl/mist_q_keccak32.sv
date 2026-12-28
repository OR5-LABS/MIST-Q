// ============================================================================
// mist_q_keccak32.sv — 32-bit MMIO wrapper around the verified Five-SIPP-AF
// Keccak-f[1600] permutation core (five_sipp_af_keccak.sv, 64-bit / 25 lanes).
//
// MIST-Q's data bus is 32 bits, so every 64-bit Keccak lane is exposed as TWO
// 32-bit words: lane[i] low @ base + i*8, high @ base + i*8 + 4. The ctrl and
// status registers follow the same low/high convention.
//
// Sub-block address map (12-bit offset within the Keccak window):
//   0x000 .. 0x0C7   state  (25 lanes; lane[i] low @ i*8, high @ i*8+4)
//   0x0D0  W lo      ctrl   — write 1 (to the low word) starts a permutation
//   0x0D8  R lo      status — bit0 = busy (1 while the 24-round f[1600] runs)
//
// A write changes one 32-bit half of the lane; the inner core has an enable for each half.
// Lane READS mux the low/high 32 bits out of the inner core's 64-bit rdata.
// ============================================================================
`default_nettype none

module mist_q_keccak32 (
  input  wire logic        clk,
  input  wire logic        rst,
  input  wire logic [11:0] addr,     // offset within the Keccak window
  input  wire logic [31:0] wdata,
  input  wire logic        we,       // 32-bit write strobe (one cycle)
  output logic [31:0] rdata,
  output logic        busy
);

  // ---- inner 64-bit Keccak core -------------------------------------------
  logic [11:0] k_addr;
  logic [63:0] k_wdata;
  logic        k_we;
  logic [63:0] k_rdata;
  logic        k_busy;

  five_sipp_af_keccak u_keccak (
    .clk(clk), .rst(rst),
    .addr(k_addr), .wdata(k_wdata), .we(k_we), .wh({is_high, !is_high}),
    .rdata(k_rdata), .busy(k_busy)
  );

  assign busy = k_busy;

  wire        is_lane = (addr[11:8] == 4'h0) && (addr[7:3] < 5'd25);
  wire [4:0]  lane_i  = addr[7:3];
  wire        is_high = addr[2];               // +4 word within the lane
  wire        is_ctrl = (addr == 12'h0D0);     // ctrl low word

  // for a lane the inner address is i*8, for ctrl it is the inner ctrl register
  assign k_addr  = is_ctrl ? 12'h100 : {4'h0, lane_i, 3'b000};
  assign k_wdata = {wdata, wdata};
  assign k_we    = we && (is_lane || is_ctrl);

  // ---- reads ---------------------------------------------------------------
  always_comb begin
    rdata = 32'h0;
    if ((addr[11:8] == 4'h0) && (addr[7:3] < 5'd25)) begin
      rdata = addr[2] ? k_rdata[63:32] : k_rdata[31:0];   // select low/high
    end else if (addr == 12'h0D8) begin
      rdata = {31'h0, k_busy};                            // status low word
    end
  end

endmodule

`default_nettype wire

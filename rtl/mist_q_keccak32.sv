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
// Lane WRITES commit on EVERY half-word write: the untouched 32 bits of the
// target lane are preserved by reading the inner core's current lane value
// (k_rdata reflects the addressed lane combinationally). A low-half write
// commits {current_high, wdata}; a high-half write commits {wdata, current_low}.
// Lane READS mux the low/high 32 bits out of the inner core's 64-bit rdata.
// ============================================================================
`default_nettype none

module mist_q_keccak32 (
  input  logic        clk,
  input  logic        rst,
  input  logic [11:0] addr,     // offset within the Keccak window
  input  logic [31:0] wdata,
  input  logic        we,       // 32-bit write strobe (one cycle)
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
    .addr(k_addr), .wdata(k_wdata), .we(k_we),
    .rdata(k_rdata), .busy(k_busy)
  );

  assign busy = k_busy;

  wire        is_lane = (addr[11:8] == 4'h0) && (addr[7:3] < 5'd25);
  wire [4:0]  lane_i  = addr[7:3];
  wire        is_high = addr[2];               // +4 word within the lane
  wire        is_ctrl = (addr == 12'h0D0);     // ctrl low word

  // The inner core's read path is purely combinational on `addr`. For a lane
  // access we present k_addr = i*8 so k_rdata is the *current* 64-bit lane;
  // this lets a half-word write preserve the other half.
  always_comb begin
    k_addr  = is_lane ? {4'h0, lane_i, 3'b000} : 12'h000;
    k_wdata = 64'h0;
    k_we    = 1'b0;
    if (we) begin
      if (is_lane) begin
        k_addr  = {4'h0, lane_i, 3'b000};                 // inner lane = i*8
        // preserve the untouched half from the current lane value
        k_wdata = is_high ? {wdata,          k_rdata[31:0]}
                          : {k_rdata[63:32], wdata};
        k_we    = 1'b1;
      end else if (is_ctrl) begin
        k_addr  = 12'h100;                                 // inner ctrl register
        k_wdata = {63'h0, wdata[0]};
        k_we    = 1'b1;
      end
    end
  end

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

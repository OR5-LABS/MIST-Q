// PMP access faults with SECURE=1, inserted into mist_es_core by pmp_access.sh. The rules are
// written again from the privileged and Smepmp specifications, without using mist_es_pmp.sv,
// and compared with what the core does, for any program, any rules, any mseccfg, any
// interrupts, any memory wait states and any debugger actions:
//   A  an access fault is reported only if the rules deny the access, with the right cause
//   B  a denied load, store or atomic always traps; a denied fetch always traps with cause 1
//   C  no data-bus access is made for a denied fetch, load, store or atomic, in any beat
//   D  an instruction that traps writes no register and no memory; then the trap CSRs are written
//   E  a denied fetch writes no CSR, does not execute MRET, does not start the divider, changes no
//      shadow stack and chooses no instruction address
//   F  the decision used for an access is the one about its address, never an older one
//   G  the time from a fetch to the trap says nothing about the bits of a denied word
// No supporting fact speaks about the content of the register file, so all this also holds when bits of it change and
// the core corrects them.
// "Denied" means: any word of the access is denied. LR reads, SC writes, the other atomics do both.
  function automatic logic fv_allowed(input logic [29:0] a, input logic m_mode, input logic r, w, x);
    logic hit, found, run, mr, mw, mx, ur, uw, ux; logic [7:0] c; logic [31:0] top, bot, care;
    found = 1'b0; fv_allowed = m_mode && !u_csr.mseccfg[1] && !(u_csr.mseccfg[0] && x);   // no rule matches
    for (int i = 0; i < NPMP; i++) begin
      c = pmpcfg_w[8*i +: 8]; top = pmpaddr_w[32*i +: 32]; bot = (i == 0) ? 32'd0 : pmpaddr_w[32*((i == 0) ? 0 : i-1) +: 32];
      run = 1'b1; for (int k = 0; k < 32; k++) begin care[k] = !run; if (!top[k]) run = 1'b0; end
      case (c[4:3])
        2'b00: hit = 1'b0;
        2'b01: hit = ({2'b00, a} >= bot) && ({2'b00, a} < top);
        2'b10: hit = ({2'b00, a} == top);
        default: hit = ((({2'b00, a} ^ top) & care) == 32'd0);
      endcase
      if (hit && !found) begin
        found = 1'b1;
        if (!u_csr.mseccfg[0]) fv_allowed = (m_mode && !c[7]) || ((!r || c[0]) && (!w || c[1]) && (!x || c[2]));
        else begin          // machine mode lockdown
          if (!c[0] && c[1]) begin          // W without R: shared regions
            mr = !c[7] || c[2]; mw = !c[7]; mx = c[7]; ur = !c[7]; uw = !c[7] && c[2]; ux = c[7];
          end else if (c[7] && c[2:0] == 3'b111) begin    // locked RWX: read-only for both
            mr = 1'b1; mw = 1'b0; mx = 1'b0; ur = 1'b1; uw = 1'b0; ux = 1'b0;
          end else begin                    // L: M-mode only, not L: U-mode only
            {mr, mw, mx} = c[7] ? {c[0], c[1], c[2]} : 3'b000; {ur, uw, ux} = c[7] ? 3'b000 : {c[0], c[1], c[2]};
          end
          fv_allowed = m_mode ? ((!r || mr) && (!w || mw) && (!x || mx)) : ((!r || ur) && (!w || uw) && (!x || ux));
        end
      end
    end
  endfunction
  wire         fv_im   = (cur_priv == 2'b11);
  wire         fv_dm   = u_csr.mstatus[17] ? (u_csr.mstatus[12:11] == 2'b11) : fv_im;     // MPRV
  wire         fv_x    = (state == S_EXEC);
  // address of the load, store or atomic: the sum of S_EXEC, kept here independently of ea_q
  logic [31:0] fv_eaq;
  always_ff @(posedge clk) if (fv_x) fv_eaq <= ea_sum;
  wire [31:0]  fv_ea   = d_is_amo ? rdata1 : fv_x ? ea_sum : fv_eaq;
  wire         fv_re   = d_mem_re || (d_is_amo && !is_sc), fv_we = d_mem_we || (d_is_amo && !is_lr);
  wire [31:0]  fv_lae  = fv_ea + ((d_is_amo || d_mem_width == 2'd2) ? 32'd3 : d_mem_width == 2'd1 ? 32'd1 : 32'd0);
  wire         fv_two  = fv_ea[31:2] != fv_lae[31:2];
  wire         fv_f1   = fv_allowed(pc[31:2], fv_im, 0, 0, 1);
  wire         fv_f2   = fv_allowed(pc[31:2] + 30'd1, fv_im, 0, 0, 1);
  wire         fv_str  = instr_len == 3'd4 && pc[1];
  wire         fv_fden = !fv_f1 || (fv_str && !fv_f2);
  wire         fv_d1   = fv_allowed(fv_ea[31:2], fv_dm, fv_re, fv_we, 0);
  wire         fv_d2   = fv_allowed(fv_lae[31:2], fv_dm, fv_re, fv_we, 0);
  wire         fv_dden = (fv_re || fv_we) && !(fv_d1 && fv_d2);
  wire         fv_amo  = (state == S_AMO1) || (state == S_AMO2) || (state == S_AMO3) || (state == S_AMO4);
  logic        fv_past = 1'b0, fv_xt, fv_wr;
  always_ff @(posedge clk) begin fv_past <= 1'b1; fv_xt <= !rst && trap; fv_wr <= rst || csr_we_eff; end
  // cycles since the last S_FETCH, without the waits for the memory; fv_dq: the first word was denied, at an odd halfword
  logic [2:0] fv_cnt; logic fv_dq;
  always_ff @(posedge clk) begin
    if (state == S_FETCH) fv_cnt <= 3'd1; else if (!(state == S_FETCH2 && mem_stall) && fv_cnt != 3'd7) fv_cnt <= fv_cnt + 3'd1;
    if (fv_x) fv_dq <= !fv_f1 && pc[1]; else if (state == S_FETCH) fv_dq <= 1'b0;
  end
  // the registered NAPOT masks belong to the rules, except in the cycle after a CSR write
  logic [NPMP-1:0] fv_mask;
  for (genvar g = 0; g < NPMP; g++) begin : g_fv
    logic [31:0] care; logic run;
    always_comb begin
      run = 1'b1; for (int k = 0; k < 32; k++) begin care[k] = !run; if (!pmpaddr_w[32*g + k]) run = 1'b0; end
      fv_mask[g] = (g_pmp.u_pmp.g_region[g].mask == ((pmpcfg_w[8*g+3 +: 2] == 2'b11) ? ~care : 32'd0));
    end
  end
  always_comb begin
    if (!fv_past) assume (rst);
    assert (!u_csr.mepc[0] && u_csr.mtvec[1:0] == 2'b00);      // also during a reset, which does not clear them
    if (fv_past && !rst) begin
      // supporting facts for the induction
      assert (state <= S_AMO4 || state == S_XB);
      assert (dbg_mode == (state == S_HALTED));
      assert (cur_priv == 2'b11 || cur_priv == 2'b00);
      assert (u_csr.mstatus[12:11] == 2'b11 || u_csr.mstatus[12:11] == 2'b00);
      assert (instr_len == 3'd4 || instr_len == 3'd2);
      assert (!pc[0] && !dpc[0]);
      if (fv_wr) assert (state == S_REQ || state == S_HALTED);
      else       assert (&fv_mask);
      if (state == S_FETCH2) assert (pc[1] && ea_q == pc && (if_second ? if_den1 == !fv_f1 : !if_den1));
      if (fv_x) assert (if_second == fv_str && (if_den1 == (fv_str && !fv_f1)));
      if (fv_x && rf_fixed) assert (!fv_fden);
      if (state == S_FIX) assert (!fv_fden && !if_den1 && if_second == fv_str);
      if (state == S_MEM || state == S_MEMB || state == S_LOAD || state == S_LOAD2 || state == S_STORE2 || fv_amo) begin
        assert (!fv_fden && ea_q == fv_ea && mis == fv_two);
        assert (d_is_amo ? (!d_mem_re && !d_mem_we && fv_ea[1:0] == 2'b00) : (d_mem_re != d_mem_we));
      end
      if (state == S_MEM || state == S_MEMB) assert (!d_is_amo);
      if (state == S_MEMB) assert (mis && fv_d1);
      if (state == S_LOAD)   assert ((d_mem_re || is_lr) && !fv_dden);
      if (state == S_LOAD2)  assert (d_mem_re && mis && !fv_dden);
      if (state == S_STORE2) assert (d_mem_we && mis && !fv_dden);
      if (fv_amo) assert (d_is_amo);
      if (fv_amo && state != S_AMO1) assert (!is_lr && !is_sc && !fv_dden);
      if (state == S_MD)  assert (d_is_md && !fv_re && !fv_we && !fv_fden);
      if (state == S_XB)  assert (d_is_xb && !fv_re && !fv_we && !fv_fden);
      if (state == S_RET) assert (d_is_jalr && !fv_re && !fv_we && !fv_fden);
      if (state == S_FETCH2) assert (fv_cnt == 3'd1);
      if (fv_x && fv_fden) assert (fv_cnt == (fv_str ? 3'd2 : 3'd1));
      if (state == S_TRAP1 && fv_dq) assert (tr_trap && !tr_irq && tr_cause == 5'd1 && !if_second == !fv_str && fv_cnt == (if_den1 ? 3'd3 : 3'd2));
      // the properties
      if (state == S_FETCH2 && !if_second)     F_first: assert (pmp_fault == !fv_f1);
      if (fv_x && !rf_fixed)                   F_fetch: assert (pmp_fault == (fv_str ? !fv_f2 : !fv_f1));
      if (state == S_MEM || state == S_AMO1)   F_data1: assert (pmp_fault == !fv_d1);
      if (state == S_MEMB)                     F_data2: assert (pmp_fault == !fv_d2);
      if (fv_x)                                A_deny:  assert (if_fault == fv_fden);
      if (fv_x && ex_trap && ex_cause == 5'd1) A_fetch: assert (fv_fden);
      if (fv_x && ex_trap)                     A_exec:  assert (ex_cause != 5'd5 && ex_cause != 5'd7);
      if (data_fault)                          A_data:  assert (fv_dden && ex_cause == (fv_we ? 5'd7 : 5'd5));
      if (fv_x && fv_fden)                     B_fetch: assert (ex_trap && ex_cause == 5'd1);
      if ((state == S_MEM || state == S_AMO1) && !fv_d1) B_data1: assert (trap);
      if (state == S_MEMB && fv_dden)          B_data2: assert (trap);
      if (commit && !trap)                     B_done:  assert (!fv_fden && !fv_dden);
      if (dmem_re || dmem_we)                  C_bus:   assert (!fv_fden && !fv_dden && (!dmem_re || fv_re) && (!dmem_we || fv_we) && fv_allowed(dmem_addr[31:2], fv_dm, dmem_re, dmem_we, 0));
      if (trap)                                D_reg:   assert (!rf_we && !dmem_we && !dmem_re && commit);
      if (fv_xt)                               D_next:  assert (state == S_TRAP1);
      if (fv_x && fv_fden)                     E_csr:   assert (!csr_we_eff && !u_csr.mret && !u_md.start && !imem_en && !rf_we);
      if (state == S_TRAP2 && fv_dq)           G_time:  assert (fv_cnt == 3'd4);
      if (u_md.busy)                           E_div:   assert (state == S_MD);
    end
  end
`ifdef FV_COVER
  always_comb if (fv_past && !rst) begin
    V_fetch:   cover (fv_x && ex_trap && ex_cause == 5'd1);
    V_store:   cover (data_fault && ex_cause == 5'd7);
    V_span_f:  cover (fv_x && ex_trap && ex_cause == 5'd1 && fv_f1);
    V_span_d:  cover (data_fault && ex_cause == 5'd5 && fv_d1);
    V_user:    cover (dmem_re && !fv_im);
    V_span_ok: cover (state == S_LOAD2 && !fv_im);
    V_amo:     cover (data_fault && ex_cause == 5'd7 && d_is_amo);
    V_amo_ok:  cover (state == S_AMO4 && !fv_im);
    V_lr_ok:   cover (state == S_LOAD && is_lr && !fv_im);
    V_ret:     cover (ret_fault);
    V_mml:     cover (fv_x && !ex_trap && u_csr.mseccfg[0]);
  end
`endif

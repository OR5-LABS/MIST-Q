// cfi_test.S — Kavacha control-flow-integrity checks on the MIST-Q SoC.
//
//   Phase A (mseccfg.CFIE = 0): an indirect jump whose target is not a landing
//     pad must NOT fault — CFI is opt-in, so conformant RV32I code still runs.
//   Phase B (CFIE = 1): the same indirect jump must raise a software-check
//     exception with mcause = 18 and mtval = 1 (missing landing pad).
//   Phase C (CFIE = 1): a return whose address was forged (the callee adds 4 to
//     ra) must raise mcause = 18, mtval = 2 (shadow-stack mismatch).
//
// tohost = 1 -> PASS. 2..6 identify the check that failed.
    .section .text.init, "ax"
    .globl _start
_start:
    la   t0, mtrap
    csrw mtvec, t0
    li   a0, 0                  // traps seen with mcause=18, mtval=1
    li   a1, 0                  // traps seen with mcause=18, mtval=2
    li   a2, 0                  // unexpected traps
    li   s0, 0                  // phase A target executed
    li   s1, 0                  // phase B target executed after resuming

    // ---- Phase A: CFI disabled, an indirect jump must not fault -----------
    la   t1, tgtA
    jalr x0, 0(t1)              // indirect forward jump (rd=x0, rs1 not a link)
    j    fail_flow
tgtA:
    addi s0, s0, 1              // plain instruction, not an lpad

    // ---- enable the CFI checks: mseccfg.CFIE (bit 10), sticky -------------
    li   t0, 0x400
    csrs 0x747, t0
    csrr t2, 0x747
    and  t2, t2, t0
    beqz t2, fail_enable

    // ---- Phase B: missing landing pad -------------------------------------
    la   t1, tgtB
    jalr x0, 0(t1)
    j    fail_flow
tgtB:
    addi s1, s1, 1              // faults the first time; runs after the trap
                                // returns (taking the trap clears the ELP)

    // ---- Phase C: forged return address -----------------------------------
    jal  ra, func               // direct call: pushes the real return address
after_bad_ret:

    // ---- verdict -----------------------------------------------------------
    li   t6, 0x20000000
    li   t0, 1
    bne  s0, t0, fail_a         // phase A target must have run exactly once
    bne  a0, t0, fail_b         // exactly one missing-landing-pad fault
    bne  a1, t0, fail_c         // exactly one forged-return fault
    bne  s1, t0, fail_resume    // phase B target ran after the trap returned
    bnez a2, fail_other         // no other traps
    li   t0, 1
    sw   t0, 0(t6)              // PASS
1:  j    1b

func:
    addi ra, ra, 4              // forge the return address
    ret                         // must fault: target != shadow-stack top

    .align 2
mtrap:
    csrr t3, mcause
    li   t4, 18                 // software check (CFI)
    bne  t3, t4, bad_trap
    csrr t5, mtval
    li   t4, 1
    beq  t5, t4, lpad_trap
    li   t4, 2
    beq  t5, t4, ret_trap
    j    bad_trap
lpad_trap:
    addi a0, a0, 1
    mret                        // resume at mepc; the ELP is clear now
ret_trap:
    addi a1, a1, 1
    la   t3, after_bad_ret      // skip the forged return
    csrw mepc, t3
    mret
bad_trap:
    addi a2, a2, 1
    csrr t3, mepc               // step over the faulting instruction
    addi t3, t3, 4
    csrw mepc, t3
    mret

fail_a:      li t0, 2
             sw t0, 0(t6)
2:           j 2b
fail_b:      li t0, 3
             sw t0, 0(t6)
3:           j 3b
fail_c:      li t0, 4
             sw t0, 0(t6)
4:           j 4b
fail_resume: li t0, 5
             sw t0, 0(t6)
5:           j 5b
fail_other:  li t0, 6
             sw t0, 0(t6)
6:           j 6b
fail_enable: li t6, 0x20000000
             li t0, 7
             sw t0, 0(t6)
7:           j 7b
fail_flow:   li t6, 0x20000000
             li t0, 8
             sw t0, 0(t6)
8:           j 8b

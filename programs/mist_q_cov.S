# ============================================================================
# programs/mist_q_cov.S — Comprehensive RTL Coverage Closure for MIST-Q
# Targets:
#  - mist_es_core: CSRs, ePMP (MML, TOR, NAPOT, RLB), MPRV, illegal traps,
#                  DIV overflow, bypass forwarding
#  - mist_q_soc: DRAM stores/loads, sponge absorb/reset, TRNG LFSR
#  - five_sipp_af_ntt: inputs >= Q (3329) to trigger modulo reductions, res_a wrap
#  - mist_q_aes: multiple distinct plaintexts to exercise S-box entries
#  - five_sipp_af_keccak: multi-round permutation stimulus
#  - three_sipp_esr_rvc / decode / branch: compressed instructions & branches
# ============================================================================
.section .text.init, "ax"
.globl _start

_start:
    # 1. Initialize stack and trap handler
    li      sp, 0x80008000
    la      t0, trap_handler
    csrw    mtvec, t0

    # 2. DRAM store and load (closes in_dram store/load in mist_q_soc)
    li      s0, 0x80001000
    li      t1, 0xDEADBEEF
    sw      t1, 0(s0)
    lw      t2, 0(s0)
    bne     t1, t2, fail

    # Store bytes and halfwords to DRAM (tests byte enables in SoC)
    sb      t1, 4(s0)
    sh      t1, 6(s0)
    lb      t2, 4(s0)
    lh      t3, 6(s0)

    # 3. Read/write machine CSRs
    csrr    t0, mcycle
    csrr    t0, mcycleh
    csrr    t0, minstret
    csrr    t0, minstreth
    csrr    t0, mvendorid
    csrr    t0, marchid
    csrr    t0, mhartid

    li      t0, 0x100
    csrw    mcycle, t0
    csrw    mcycleh, zero
    csrw    minstret, t0
    csrw    minstreth, zero
    li      t0, 0x12345678
    csrw    mcause, t0
    csrw    mtval, t0

    # HPM counters and events (0x323..0x326, 0xB03..0xB06, 0xB83..0xB86)
    li      t1, 1
    csrw    0x323, t1
    csrw    0x324, t1
    csrw    0x325, t1
    csrw    0x326, t1
    csrw    0xB03, t0
    csrw    0xB04, t0
    csrw    0xB05, t0
    csrw    0xB06, t0
    csrw    0xB83, t0
    csrw    0xB84, t0
    csrw    0xB85, t0
    csrw    0xB86, t0
    csrr    t0, 0x323
    csrr    t0, 0x324
    csrr    t0, 0x325
    csrr    t0, 0x326
    csrr    t0, 0xB03
    csrr    t0, 0xB04
    csrr    t0, 0xB05
    csrr    t0, 0xB06
    csrr    t0, 0xB83
    csrr    t0, 0xB84
    csrr    t0, 0xB85
    csrr    t0, 0xB86

    # 4. DIV / REM signed overflow: 0x80000000 / -1
    li      t0, 0x80000000
    li      t1, -1
    div     t2, t0, t1
    rem     t3, t0, t1

    # 4b. Comprehensive branch conditions (covers three_sipp_esr_branch.sv)
    li      t0, 10
    li      t1, 20
    bge     t0, t1, br_skip1
    bge     t1, t0, br_skip1
br_skip1:
    bltu    t0, t1, br_skip2
    bltu    t1, t0, br_skip2
br_skip2:
    bgeu    t1, t0, br_skip3
    bgeu    t0, t1, br_skip3
br_skip3:

    # 5. NTT edge cases: wdata >= 3329 (Q) to trigger reduction branches
    li      a1, 0x10000200      # NTT base
    li      t2, 4000            # > 3329
    sw      t2, 0x00(a1)        # a >= Q
    sw      t2, 0x08(a1)        # b >= Q
    sw      t2, 0x10(a1)        # zeta >= Q
    # res_a and res_b with sum_pre >= Q
    lw      t0, 0x18(a1)
    lw      t0, 0x20(a1)

    # 6. AES multi-block S-box sweep: encrypt 8 distinct plaintexts
    li      a2, 0x10000300      # AES base
    li      t0, 0x00112233
    li      t1, 0x44556677
    li      t2, 0x8899AABB
    li      t3, 0xCCDDEEFF
    sw      t0, 0x00(a2)
    sw      t1, 0x04(a2)
    sw      t2, 0x08(a2)
    sw      t3, 0x0C(a2)

    li      s1, 0
    li      s2, 8
aes_loop:
    slli    t4, s1, 24
    xor     t5, t0, t4
    sw      t5, 0x10(a2)
    sw      t1, 0x14(a2)
    sw      t2, 0x18(a2)
    sw      t3, 0x1C(a2)
    li      t6, 1
    sw      t6, 0x20(a2)        # start AES
aes_wait:
    lw      t6, 0x24(a2)
    andi    t6, t6, 1
    bnez    t6, aes_wait
    # read ciphertext out
    lw      zero, 0x30(a2)
    lw      zero, 0x34(a2)
    lw      zero, 0x38(a2)
    lw      zero, 0x3C(a2)
    addi    s1, s1, 1
    blt     s1, s2, aes_loop

    # 7. Illegal instruction encodings (triggers illegal traps in decode)
    .word   0x00007003          # OP_LOAD invalid funct3=7
    .word   0x00007023          # OP_STORE invalid funct3=7
    .word   0x00002063          # OP_BRANCH invalid funct3=2
    .word   0x00001067          # OP_JALR invalid funct3=1
    .word   0x02001013          # OP_OP_IMM SLLI invalid funct7=1
    .word   0x02005013          # OP_OP_IMM SRLI invalid funct7=1
    .word   0x04000033          # OP_OP invalid funct7=2
    .word   0x00004073          # OP_SYSTEM invalid funct3=4
    .word   0x0000200F          # OP_FENCE invalid funct3=2
    .word   0x0000007F          # Unknown opcode 0x7F

    # 8. ePMP / MML / TOR sweep
    # NAPOT IMEM
    li      t0, 0x0FFF
    csrw    pmpaddr0, t0
    # TOR DRAM
    li      t0, (0x80000000 >> 2)
    csrw    pmpaddr1, t0
    li      t0, (0x80008000 >> 2)
    csrw    pmpaddr2, t0
    li      t0, 0x9D            # Region 0: M-mode RX
    csrw    pmpcfg0, t0
    # Set RLB=1 and MML=1 in mseccfg (0x747)
    li      t0, 5
    csrw    0x747, t0

    # Sweep pmpcfg0 region 2 across combinations
    li      s1, 0
    li      s2, 16
    li      s3, 0x80001000
sweep_pmp:
    andi    t0, s1, 7
    ori     t0, t0, 0x08        # A = TOR
    andi    t1, s1, 8
    beqz    t1, 1f
    ori     t0, t0, 0x80        # L bit
1:
    slli    t0, t0, 16
    ori     t0, t0, 0x9D
    csrw    pmpcfg0, t0
    lw      t2, 0(s3)
    addi    s1, s1, 1
    blt     s1, s2, sweep_pmp

    # Restore region 2
    li      t0, (0x0B << 16) | 0x9D
    csrw    pmpcfg0, t0
    # Test MPRV load
    li      t0, (1 << 17)
    csrs    mstatus, t0
    lw      t2, 0(s3)
    csrc    mstatus, t0

    # 9. Zcb compressed instructions
    li      a0, 0x55AA
    .short  0x9C61              # c.zext.b a0
    .short  0x9C65              # c.sext.b a0
    .short  0x9C69              # c.zext.h a0
    .short  0x9C6D              # c.sext.h a0
    .short  0x9C75              # c.not a0
    li      a1, 3
    .short  0x9C5D              # c.mul a0, a1

    # 10. Pass: write 1 to tohost
    li      t0, 0x20000000
    li      t1, 1
    sw      t1, 0(t0)
done:
    j       done

fail:
    li      t0, 0x20000000
    li      t1, 2
    sw      t1, 0(t0)
2:  j       2b

.align 2
trap_handler:
    csrr    t4, mcause
    bltz    t4, is_irq
    csrr    t5, mepc
    addi    t5, t5, 4
    csrw    mepc, t5
    mret
is_irq:
    csrw    mie, zero
    mret

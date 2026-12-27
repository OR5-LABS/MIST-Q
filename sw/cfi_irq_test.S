// cfi_irq_test.S - control-flow integrity together with calls, interrupts and traps.
// Runs on the core with SECURE=1 and a CLINT. tohost = 1 when all checks pass, else bit
// n+1 is set for each check n that failed.
    .option norvc
    .option norelax
.macro CHECK n, reg, val
    li   t5, \val
    beq  \reg, t5, 77f
    li   t5, 1 << (\n + 1)
    or   s11, s11, t5
77:
.endm
.macro LPAD
    auipc x0, 0
.endm
    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80004000
    li   s11, 0
    li   s0, 0x02000000           // msip
    li   s3, 0                    // violations: missing landing pad
    li   s4, 0                    // violations: return address
    li   s5, 0                    // interrupts
    li   s6, 0                    // other traps
    la   t0, trap
    csrw mtvec, t0
    li   t0, 0x400
    csrs 0x747, t0
    csrc 0x747, t0                // the enable cannot be cleared
    csrr a0, 0x747
    CHECK 0, a0, 0x400
    csrwi mie, 8

    // 1: calls, indirect calls and returns in every form are accepted
    li   s1, 0
    jal  ra, leaf
    jal  t0, leaf5
    la   t1, padleaf
    jalr ra, 0(t1)
    .option rvc
    c.jalr t1
    c.nop                        // keeps the alignment
    .option norvc
    li   a0, 20
    jal  ra, nest                 // 21 nested calls
    la   t1, target
    jr   t1
    li   s1, 100
back:
    CHECK 1, s1, 29
    CHECK 1, s3, 0
    CHECK 1, s4, 0

    // 2: an interrupt that arrives between an indirect jump and its target does not hide
    // a missing landing pad. The jump is started with the interrupt line rising at every
    // possible moment.
    li   s7, 0
2:  la   s8, nopad
    li   s9, 0x0200BFF8           // mtime
    li   s10, 0x02004000          // mtimecmp
    li   t0, -1
    sw   t0, 4(s10)
    lw   t1, 0(s9)
    addi t1, t1, 8
    add  t1, t1, s7
    li   t2, 0x80
    csrw mie, t2
    csrsi mstatus, 8
    sw   t1, 0(s10)
    sw   zero, 4(s10)             // the timer fires some cycles later
    nop
    nop
    nop
    jr   s8
nopad:
    addi s1, s1, 1
    csrci mstatus, 8
    csrw mie, zero
    addi s7, s7, 1
    li   t0, 40
    bne  s7, t0, 2b
    CHECK 2, s3, 40
    CHECK 2, s1, 69
    sltiu a0, s5, 20              // most of them really were interrupted
    CHECK 2, a0, 0

    // 3: an interrupt inside a call chain: the handler makes calls, the returns still match
    li   t0, 0x02004004
    li   t1, -1
    sw   t1, 0(t0)
    li   s4, 0
    li   s5, 0
    csrwi mie, 8
    li   a0, 15
    li   t0, 1
    csrsi mstatus, 8
    sw   t0, 0(s0)
    jal  ra, nest
    CHECK 3, s4, 0
    CHECK 3, s5, 1

    // 4: a changed return address is caught, also when it comes from the stack
    li   s4, 0
    jal  ra, smash
smash_ret:
    CHECK 4, s4, 1
    CHECK 4, s6, 0

    li   t0, 0x20000000
    li   t1, 1
    beqz s11, 1f
    mv   t1, s11
1:  sw   t1, 0(t0)
2:  j    2b

leaf:  addi s1, s1, 1
    ret
leaf5: addi s1, s1, 1
    jr   t0
    .balign 4
padleaf: LPAD
    addi s1, s1, 2
    ret
    .balign 4
target: LPAD
    addi s1, s1, 2
    j    back
nest: addi sp, sp, -4
    sw   ra, 0(sp)
    addi s1, s1, 1
    beqz a0, 1f
    addi a0, a0, -1
    jal  ra, nest
1:  lw   ra, 0(sp)
    addi sp, sp, 4
    ret
smash: addi sp, sp, -4
    sw   ra, 0(sp)
    la   t1, leaf
    sw   t1, 0(sp)                // an overflow of a buffer would do this
    lw   ra, 0(sp)
    addi sp, sp, 4
    ret

    .balign 4
trap:
    addi sp, sp, -16
    sw   ra, 0(sp)
    sw   t0, 4(sp)
    sw   t1, 8(sp)
    csrr t0, mcause
    bltz t0, irq
    li   t1, 18
    bne  t0, t1, other
    csrr t0, mtval
    li   t1, 1
    beq  t0, t1, 1f
    addi s4, s4, 1
    la   t0, smash_ret            // a forged return: continue after the call
    csrw mepc, t0
    j    out
1:  addi s3, s3, 1                // a missing landing pad: run the target
    j    out
other: addi s6, s6, 1
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    j    out
irq: addi s5, s5, 1
    sw   zero, 0(s0)              // msip
    li   t0, 0x02004004
    li   t1, -1
    sw   t1, 0(t0)                // mtimecmp
    jal  ra, hleaf
out: lw   ra, 0(sp)
    lw   t0, 4(sp)
    lw   t1, 8(sp)
    addi sp, sp, 16
    mret
hleaf: ret

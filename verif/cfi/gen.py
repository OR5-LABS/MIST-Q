#!/usr/bin/env python3
"""gen.py <seed> <snippets> <out.S>: random program for tb_cfi.sv: calls, returns and indirect jumps in every form, right and wrong.
A wrong return can also go back. s2 is the address of the next snippet, s8 the highest one so far: the trap handler continues there,
also after the interrupt with which the bench ends a loop, so nearly every program ends. If the checks were never switched on it runs twice."""
import random, sys
seed, n, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
R = random.Random(seed); L = []; lab = 0
def e(*x): L.extend("    " + i for i in x)
def new(p="l"):
    global lab; lab += 1; return f"{p}{lab}"
def filler(k=2):
    for _ in range(R.randrange(k + 1)):
        e(R.choice(["addi a0, a0, 1", "c.addi a1, 3", "mul a2, a0, a1", "lw a3, 0(sp)", "sw a0, 4(sp)", "xor a4, a0, a1", "sh1add a5, a0, a1",
                    "clmul a5, a0, a1", "lw a3, 5(sp)", "amoadd.w a4, a0, (sp)", "csrr a4, mscratch", "c.nop", "divu a2, a0, a1", "li a6, 0x12345", "auipc x0, 1"]))
def pad(p): 
    if R.random() < p: e("auipc x0, %d" % R.randrange(4))
funcs = []
def function():
    f = new("f"); link = R.choice(["ra", "t0"]); kind = R.randrange(10); lp = R.random() < 0.8
    funcs.append((f, link)); L.append(f"    .balign {R.choice([2, 2, 4])}"); L.append(f"{f}:"); pad(1 if lp else 0); filler()
    if kind == 0: e(f"jr {link}")
    elif kind == 1: e(f"jalr x0, 0({link})")
    elif kind == 2: e(f"jalr a7, 0({link})")                      # a return that writes another register
    elif kind == 3: e(f"addi {link}, {link}, {R.choice([-4, -2, 2, 4, 8])}", f"jr {link}")            # forged
    elif kind == 4: k = R.choice([-8, 6, 16]); e(f"addi {link}, {link}, {-k}", f"jalr x0, {k}({link})")
    elif kind == 5: e(f"sw {link}, 8(sp)", f"lw {link}, 8(sp)", f"addi {link}, {link}, 1", f"jalr x0, 0({link})")      # bit 0 is cleared
    elif kind == 6: e("mv a7, " + link, "jr a7")                      # not a return: an indirect jump to a place without a pad
    elif kind == 7: e(f"la {link}, {R.choice(funcs)[0]}", f"jr {link}")       # a return to a function
    elif R.random() < 0.5: e(f"xori {link}, {link}, {1 << R.randrange(1, 11)}", f"jr {link}")       # one wrong bit
    else: e(f"lui a7, {1 << R.randrange(0, 20)}", f"xor {link}, {link}, a7", f"jr {link}")          # one of the high bits
L.append('    .option norelax\n    .section .text.init, "ax"\n    .globl _start\n_start:')
e("li sp, 0x80004000", "la a0, trap", "csrw mtvec, a0", "li a0, 0x808", "csrw mie, a0", "csrsi mstatus, 8", "li a1, 5", "li s0, 0x1fff", "slli s0, s0, 19", "csrw pmpaddr0, s0", "li a0, -1", "csrw pmpaddr0, a0", "csrwi pmpcfg0, 0x1f")
early = R.random() < 0.5; on = R.randrange(4) if early else R.randrange(n // 4 + 1)      # early: returns while the shadow stack is empty
body = L; L = []
for _ in range(12): function()
fs = L; L = body
for i in range(n):
    nx = new("n"); e(f"la s2, {nx}", "bgeu s8, s2, 1f", "mv s8, s2"); L.append("1:")
    if i == 0: L.append("first:")
    if i == on: e("li a0, 0x400", R.choice(["csrs 0x747, a0", "csrw 0x747, a0"]))
    if R.random() < 0.1: e("csrci mstatus, 8", "c.nop", "csrsi mstatus, 8")
    filler(); f, link = R.choice(funcs); k = 7 if early and i < 4 else R.randrange(14)
    if k in (0, 1): e(f"jal {link}, {f}")
    elif k in (2, 3): e(f"la t1, {f}", f"jalr {link}, 0(t1)")
    elif k == 4: e(f"la t1, {f}", "c.jalr t1" if link == "ra" else "jalr t0, 0(t1)")
    elif k == 5: e(f"la t1, {f}", "mv ra, s2", "mv t0, s2", R.choice(["c.jr t1", "jr t1"]))                 # a jump: the return then has no call
    elif k == 6: t = new("t"); e(f"la t1, {t}", "jr t1", ".balign %d" % R.choice([2, 4]), "c.nop"); L.append(f"{t}:"); pad(0.6); filler()
    elif k == 7: e("mv ra, s2" if not early or R.random() < 0.5 else "li ra, 0", "ret")      # a return without a call; 0 is what an unused stack entry holds
    elif k == 8:                                                         # nesting, sometimes deeper than the stack
        d = R.choice([3, 20, 63, 64, 65, 70]); g, h = new("g"), new("h"); e(f"li s4, {d}", "mv s5, sp", f"jal ra, {g}", f"j {h}"); L.append(f"{g}:")
        e("addi sp, sp, -4", "sw ra, 0(sp)", "addi s4, s4, -1", f"beqz s4, 1f", f"jal ra, {g}"); L.append("1:"); e("lw ra, 0(sp)", "addi sp, sp, 4", "ret"); L.append(f"{h}:"); e("mv sp, s5")
    elif k == 9: t = new("t"); e(f"la t1, {t}", "jr t1"); L.append(f"{t}:"); e(R.choice(["ecall", "ebreak", ".word 0", "csrr a0, 0x7c0", "lw a0, 0(sp)", "jr s2", "mret"]) if R.random() < 0.5 else "auipc x0, 0", )
    elif k == 10: t = new("t"); e(f"la t0, {t}", "jalr ra, 0(t0)"); L.append(f"{t}:"); pad(0.7)          # a call through x5
    elif k == 11: e(f"la ra, {f}", "jalr t0, 0(ra)")
    elif k == 12: e("la a0, 1f + 1", "jalr x0, 0(a0)"); L.append("1:"); pad(0.7)
    else: e("mv t0, s2", ".word 0x00029067" if R.random() < 0.5 else "jalr x0, 0(t0)")             # a return with a wrong funct3 is illegal
    L.append(f"{nx}:")
e("la s2, _start2", "j _start2"); L.append("_start2:"); e("csrr a0, 0x747", "slli a0, a0, 21", "bltz a0, 1f", "li a0, 0x400", "csrs 0x747, a0", "li s8, 0", "la a0, _start", "csrw mepc, a0", "li a0, 0x1880", "csrs mstatus, a0", "mret"); L.append("1:"); e("li sp, 0x80004000", "li t6, 0x20000000", "li a0, 1", "sw a0, 0(t6)", "1: j 1b")
L += fs
L.append("""    .balign 4
trap:
    csrw mscratch, s6
    csrr s6, mcause
    bltz s6, 3f
    addi s6, s6, -18
    bnez s6, 2f
    csrr s6, mtval
    addi s6, s6, -1
    bnez s6, 2f
    csrr s6, mscratch          # missing pad: run the instruction
    mret
2:  li sp, 0x80004000
    csrw mepc, s8              # anything else: the next snippet
    li s6, 0x1880
    csrs mstatus, s6
    csrr s6, mscratch
    mret
3:  andi s6, s6, 8
    bnez s6, 2b                # external interrupt: the bench found a loop
    sw ra, -64(sp)             # software interrupt: calls a function, as real handlers do
    sw t1, -68(sp)
    la t1, 4f
    jalr ra, 0(t1)
    lw ra, -64(sp)
    lw t1, -68(sp)
    csrr s6, mscratch
    mret
4:  auipc x0, 0
    ret""")
open(out, "w").write("\n".join(L) + "\n")

# mist_q_smoke.S — exercises the security block of MIST-Q.
#   1. capability ID reads 0x50510001 (identification)
#   2. the PRNG returns two different words (it advances on read)
#   3. the word mixer (non-cryptographic) changes after a write
#   4. Keccak-f[1600]   5. ML-KEM butterfly   6. AES-128   8. SHA-256: known results
#   7. AES and SHA-256 take the same number of cycles for two inputs
# Reports PASS (tohost=1) only if all of them hold, else FAIL (tohost=2).
    .section .text.init, "ax"
    .globl _start
_start:
    li   sp, 0x80008000
    li   t0, 0x10000000        # PQC block base

    # (1) capability / ID register
    lw   t1, 4(t0)
    li   t2, 0x50510001
    bne  t1, t2, fail

    # (2) PRNG: two consecutive reads must differ
    lw   t3, 0(t0)
    lw   t4, 0(t0)
    beq  t3, t4, fail

    # (3) sponge digest must change after an absorb
    sw   zero, 12(t0)          # reset sponge to the IV
    lw   t5, 8(t0)             # digest == IV
    li   t6, 0x11111111
    sw   t6, 8(t0)             # absorb one word
    lw   a0, 8(t0)             # new digest
    beq  a0, t5, fail          # must differ from the IV

    # ------------------------------------------------------------------
    # (4) Keccak-f[1600]: run one permutation on a known input and
    #     check output lanes against the reference (Python-derived).
    #     Keccak window base = 0x1000_0100. Each 64-bit lane is two words:
    #       lane[i] low @ base + i*8, high @ base + i*8 + 4.
    #     ctrl @ base+0xD0 (write 1 = start), status @ base+0xD8 (bit0=busy).
    #
    #     Input:  lane[0] = 0x0000000000000001, all other lanes = 0.
    #     Expected output (from a separate model in Python):
    #       lane[0]  = 0xE2A944396F0B13C6
    #       lane[1]  = 0x70FEC06CEB0B06C4
    #       lane[24] = 0xF5A843755D5374AF
    # ------------------------------------------------------------------
    li   a1, 0x10000100        # Keccak window base (lane[0] low)

    # zero all 25 lanes (200 bytes = 50 words), then set lane0.low = 1
    li   t0, 0                 # word offset
    li   t1, 200               # 25 lanes * 8 bytes
kz: add  t2, a1, t0
    sw   zero, 0(t2)
    addi t0, t0, 4
    blt  t0, t1, kz
    li   t3, 1
    sw   t3, 0(a1)             # lane[0] low = 1

    # start the permutation
    li   t4, 1
    sw   t4, 0xD0(a1)          # ctrl = 1

    # poll status until busy clears
kw: lw   t5, 0xD8(a1)
    andi t5, t5, 1
    bnez t5, kw

    # check lane[0] = 0xE2A944396F0B13C6
    lw   t0, 0(a1)             # lane0 low
    li   t1, 0x6F0B13C6
    bne  t0, t1, fail
    lw   t0, 4(a1)             # lane0 high
    li   t1, 0xE2A94439
    bne  t0, t1, fail

    # check lane[1] low = 0xEB0B06C4  (offset 1*8 = 8)
    lw   t0, 8(a1)
    li   t1, 0xEB0B06C4
    bne  t0, t1, fail
    lw   t0, 12(a1)            # lane1 high = 0x70FEC06C
    li   t1, 0x70FEC06C
    bne  t0, t1, fail

    # check lane[24] = 0xF5A843755D5374AF  (offset 24*8 = 192)
    lw   t0, 192(a1)          # lane24 low = 0x5D5374AF
    li   t1, 0x5D5374AF
    bne  t0, t1, fail
    lw   t0, 196(a1)          # lane24 high = 0xF5A84375
    li   t1, 0xF5A84375
    bne  t0, t1, fail

    # ------------------------------------------------------------------
    # (5) Kyber (ML-KEM) NTT butterfly: q = 3329.
    #     res_a = (a + zeta*b) mod q,  res_b = (a - zeta*b) mod q.
    #     NTT window base = 0x1000_0200.
    #       +0x00 W a · +0x08 W b · +0x10 W zeta
    #       +0x18 R res_a · +0x20 R res_b · +0x28 R prod_mod · +0x30 R q
    #
    #   Vector 1 (Python-computed): a=100, b=200, zeta=17
    #       prod_mod = (17*200) mod 3329 = 3400 mod 3329 = 71   (0x47)
    #       res_a    = (100 + 71) mod 3329 = 171                (0xAB)
    #       res_b    = (100 - 71) mod 3329 = 29                 (0x1D)
    #   Negative-control note: if the butterfly ignored zeta (used zeta=1)
    #     res_a would be (100+200) mod q = 300, not 171, and this test would
    #     store 2 to tohost — so the check exercises zeta*b mod q.
    # ------------------------------------------------------------------
    li   a1, 0x10000200        # NTT window base

    # q constant sanity: must read 3329 (0xD01)
    lw   t0, 0x30(a1)
    li   t1, 3329
    bne  t0, t1, fail

    li   t2, 100
    sw   t2, 0x00(a1)          # a    = 100
    li   t2, 200
    sw   t2, 0x08(a1)          # b    = 200
    li   t2, 17
    sw   t2, 0x10(a1)          # zeta = 17

    lw   t0, 0x28(a1)          # prod_mod
    li   t1, 71
    bne  t0, t1, fail
    lw   t0, 0x18(a1)          # res_a
    li   t1, 171
    bne  t0, t1, fail
    lw   t0, 0x20(a1)          # res_b
    li   t1, 29
    bne  t0, t1, fail

    # Vector 2 (wrap path, a < prod_mod): a=5, b=1000, zeta=3
    #   prod_mod = (3*1000) mod 3329 = 3000        (0xBB8)
    #   res_a    = (5 + 3000) mod 3329 = 3005      (0xBBD)
    #   res_b    = (5 - 3000) mod 3329 = 5+3329-3000 = 334 (0x14E)
    li   t2, 5
    sw   t2, 0x00(a1)          # a    = 5
    li   t2, 1000
    sw   t2, 0x08(a1)          # b    = 1000
    li   t2, 3
    sw   t2, 0x10(a1)          # zeta = 3

    lw   t0, 0x28(a1)          # prod_mod
    li   t1, 3000
    bne  t0, t1, fail
    lw   t0, 0x18(a1)          # res_a
    li   t1, 3005
    bne  t0, t1, fail
    lw   t0, 0x20(a1)          # res_b (exercises the a+q-prod_mod wrap)
    li   t1, 334
    bne  t0, t1, fail

    # ------------------------------------------------------------------
    # (6) AES-128 (FIPS-197) block encryption. AES window base 0x1000_0300.
    #     +0x00..0x0C W key0..3 · +0x10..0x1C W pt0..3 · +0x20 W ctrl
    #     (bit0=start, bit1=DIT-enforce) · +0x24 R status(bit0=busy) ·
    #     +0x30..0x3C R ct0..3.
    #     KAT: key=000102..0f, pt=00112233..ffff ->
    #          ct = 69c4e0d8 6a7b0430 d8cdb780 70b4c55a
    # ------------------------------------------------------------------
    li   a1, 0x10000300        # AES window base

    li   t0, 0x00010203
    sw   t0, 0x00(a1)          # key0
    li   t0, 0x04050607
    sw   t0, 0x04(a1)          # key1
    li   t0, 0x08090a0b
    sw   t0, 0x08(a1)          # key2
    li   t0, 0x0c0d0e0f
    sw   t0, 0x0C(a1)          # key3
    li   t0, 0x00112233
    sw   t0, 0x10(a1)          # pt0
    li   t0, 0x44556677
    sw   t0, 0x14(a1)          # pt1
    li   t0, 0x8899aabb
    sw   t0, 0x18(a1)          # pt2
    li   t0, 0xccddeeff
    sw   t0, 0x1C(a1)          # pt3

    # start + DIT-enforce, and COUNT cycles until busy clears (s2 = count A)
    li   t0, 3
    sw   t0, 0x20(a1)          # ctrl = start | DIT
    li   s2, 0                 # cycle counter A
aesw1:
    addi s2, s2, 1
    lw   t5, 0x24(a1)          # status
    andi t5, t5, 1
    bnez t5, aesw1

    # check ciphertext against the FIPS-197 KAT
    lw   t0, 0x30(a1)
    li   t1, 0x69c4e0d8
    bne  t0, t1, fail
    lw   t0, 0x34(a1)
    li   t1, 0x6a7b0430
    bne  t0, t1, fail
    lw   t0, 0x38(a1)
    li   t1, 0xd8cdb780
    bne  t0, t1, fail
    lw   t0, 0x3C(a1)
    li   t1, 0x70b4c55a
    bne  t0, t1, fail

    # ------------------------------------------------------------------
    # (7) Equal cycle counts for AES: encrypt a SECOND, different
    #     input under DIT and confirm the busy-cycle count is IDENTICAL
    #     to the first (s2). Input-dependent timing would make s3 != s2.
    #     key = all-zero, pt = all-0xFF.
    # ------------------------------------------------------------------
    sw   zero, 0x00(a1)
    sw   zero, 0x04(a1)
    sw   zero, 0x08(a1)
    sw   zero, 0x0C(a1)
    li   t0, 0xffffffff
    sw   t0, 0x10(a1)
    sw   t0, 0x14(a1)
    sw   t0, 0x18(a1)
    sw   t0, 0x1C(a1)
    li   t0, 3
    sw   t0, 0x20(a1)          # ctrl = start | DIT
    li   s3, 0                 # cycle counter B
aesw2:
    addi s3, s3, 1
    lw   t5, 0x24(a1)
    andi t5, t5, 1
    bnez t5, aesw2
    bne  s2, s3, fail          # constant-time: counts must match

    # ------------------------------------------------------------------
    # (8) SHA-256 (FIPS-180-4) one-block compression. Window base 0x1000_0400.
    #     +0x00..0x3C W m0..m15 · +0x40 W ctrl(bit0=start,bit1=DIT) ·
    #     +0x44 R status(bit0=busy) · +0x50..0x6C R h0..h7.
    #     KAT: padded "abc" = {0x61626380, 0*14, 0x18} ->
    #       ba7816bf 8f01cfea 414140de 5dae2223 b00361a3 96177a9c b410ff61 f20015ad
    # ------------------------------------------------------------------
    li   a1, 0x10000400        # SHA window base

    li   t0, 0x61626380
    sw   t0, 0x00(a1)          # m0 = "abc" + 0x80 pad
    # zero m1..m14
    li   t2, 0x04              # offset
    li   t3, 0x3C              # last word offset (m15)
shz:
    add  t4, a1, t2
    sw   zero, 0(t4)
    addi t2, t2, 4
    blt  t2, t3, shz
    li   t0, 0x00000018        # m15 = bit length (24)
    sw   t0, 0x3C(a1)

    # start + DIT, count cycles (s4 = count A)
    li   t0, 3
    sw   t0, 0x40(a1)
    li   s4, 0
shw1:
    addi s4, s4, 1
    lw   t5, 0x44(a1)
    andi t5, t5, 1
    bnez t5, shw1

    # check digest against the KAT
    lw   t0, 0x50(a1)
    li   t1, 0xba7816bf
    bne  t0, t1, fail
    lw   t0, 0x54(a1)
    li   t1, 0x8f01cfea
    bne  t0, t1, fail
    lw   t0, 0x58(a1)
    li   t1, 0x414140de
    bne  t0, t1, fail
    lw   t0, 0x5C(a1)
    li   t1, 0x5dae2223
    bne  t0, t1, fail
    lw   t0, 0x60(a1)
    li   t1, 0xb00361a3
    bne  t0, t1, fail
    lw   t0, 0x64(a1)
    li   t1, 0x96177a9c
    bne  t0, t1, fail
    lw   t0, 0x68(a1)
    li   t1, 0xb410ff61
    bne  t0, t1, fail
    lw   t0, 0x6C(a1)
    li   t1, 0xf20015ad
    bne  t0, t1, fail

    # Equal cycle counts for SHA: hash a different block, cycle count must match s4.
    li   t0, 0xdeadbeef
    sw   t0, 0x00(a1)
    li   t2, 0x04
    li   t3, 0x40
shz2:
    add  t4, a1, t2
    sw   zero, 0(t4)
    addi t2, t2, 4
    blt  t2, t3, shz2
    li   t0, 3
    sw   t0, 0x40(a1)
    li   s5, 0
shw2:
    addi s5, s5, 1
    lw   t5, 0x44(a1)
    andi t5, t5, 1
    bnez t5, shw2
    bne  s4, s5, fail          # SHA constant-time: counts must match

    # all checks passed
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b

fail:
    li   t0, 0x20000000
    li   t1, 2
    sw   t1, 0(t0)
2:  j    2b

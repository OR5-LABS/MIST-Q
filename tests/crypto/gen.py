#!/usr/bin/env python3
"""gen.py > vectors.txt : test vectors for the four crypto blocks of MIST-Q.

A  key plaintext ciphertext      AES-128: FIPS-197 and SP 800-38A examples, then random, computed by OpenSSL
S  block digest                  SHA-256 of a one-block message (0 to 55 bytes), computed by hashlib
K  state-in state-out            Keccak-f[1600]: every permutation of SHA3-256/SHA3-512/SHAKE128 of random
                                 messages; the model below is checked against hashlib for each message
N  a b zeta a+zeta*b a-zeta*b    Kyber butterfly modulo 3329
"""
import hashlib, random, subprocess
random.seed(2026); rb = random.randbytes
def aes(k, p): return subprocess.run(["openssl", "enc", "-aes-128-ecb", "-nopad", "-K", k.hex()], input=p, capture_output=True, check=True).stdout
k = bytes(range(16)); p = bytes.fromhex("00112233445566778899aabbccddeeff"); c = aes(k, p); assert c.hex() == "69c4e0d86a7b0430d8cdb78070b4c55a"; print("A", k.hex(), p.hex(), c.hex())
k = bytes.fromhex("2b7e151628aed2a6abf7158809cf4f3c")
for p, e in (("6bc1bee22e409f96e93d7e117393172a", "3ad77bb40d7a3660a89ecaf32466ef97"), ("ae2d8a571e03ac9c9eb76fac45af8e51", "f5d3d58503b9699de785895a96fdbaaf"),
             ("30c81c46a35ce411e5fbc1191a0a52ef", "43b1cd7f598ece23881b00e3ed030688"), ("f69f2445df4f9b17ad2b417be66c3710", "7b0c785e27e8ad3f8223207104725dd4")):
    assert aes(k, bytes.fromhex(p)).hex() == e; print("A", k.hex(), p, e)
for _ in range(20):                       # 20 keys, 50 blocks each
    k = rb(16); p = rb(800); c = aes(k, p)
    for i in range(0, 800, 16): print("A", k.hex(), p[i:i+16].hex(), c[i:i+16].hex())
for n in list(range(56)) * 8 + [3]:
    m = b"abc" if n == 3 else rb(n); print("S", (m + b"\x80" + bytes(55 - n) + (8 * n).to_bytes(8, "big")).hex(), hashlib.sha256(m).hexdigest())

M = (1 << 64) - 1; rol = lambda x, n: ((x << n) | (x >> (64 - n))) & M if n else x
def rc():
    r, out = 1, []
    for _ in range(24):
        v = 0
        for j in range(7):
            if r & 1: v |= 1 << ((1 << j) - 1)
            r = (r << 1) ^ (0x171 if r & 0x80 else 0)
        out.append(v)
    return out
RC = rc()
def keccak_f(a):
    a = a[:]
    for r in RC:
        c = [a[x] ^ a[x+5] ^ a[x+10] ^ a[x+15] ^ a[x+20] for x in range(5)]
        a = [a[i] ^ c[(i-1) % 5] ^ rol(c[(i+1) % 5], 1) for i in range(25)]
        b = [0] * 25; x, y, t = 1, 0, a[1]; b[0] = a[0]
        for i in range(24):
            x, y = y, (2*x + 3*y) % 5; b[x + 5*y], t = rol(t, (i+1)*(i+2)//2 % 64), a[x + 5*y]
        a = [b[i] ^ (~b[i - i % 5 + (i+1) % 5] & M & b[i - i % 5 + (i+2) % 5]) for i in range(25)]; a[0] ^= r
    return a
hx = lambda s: "".join("%016x" % v for v in reversed(s))
for ref, rate, pad, n in ((hashlib.sha3_256, 136, 6, 32), (hashlib.sha3_512, 72, 6, 64), (hashlib.shake_128, 168, 0x1f, 32)):
    for _ in range(25):
        m = rb(random.randrange(400)); d = bytearray(m + bytes([pad]) + bytes(-(len(m) + 1) % rate)); d[-1] |= 0x80; s = [0] * 25
        for i in range(0, len(d), rate):
            for j in range(rate // 8): s[j] ^= int.from_bytes(d[i+8*j:i+8*j+8], "little")
            t = keccak_f(s); print("K", hx(s), hx(t)); s = t
        h = ref(m); assert b"".join(v.to_bytes(8, "little") for v in s)[:n] == (h.digest(n) if n and ref is hashlib.shake_128 else h.digest())
Q = 3329; edge = [0, 1, Q // 2, Q - 1]; zetas = [pow(17, int(f"{i:07b}"[::-1], 2), Q) for i in range(128)]
L = [(a, b, z) for a in edge for b in edge for z in edge] + [(random.randrange(Q), random.randrange(Q), z) for z in zetas for _ in range(40)] + [tuple(random.randrange(Q) for _ in range(3)) for _ in range(5000)]
for a, b, z in L: print("N", "%x %x %x %x %x" % (a, b, z, (a + z * b) % Q, (a - z * b) % Q))

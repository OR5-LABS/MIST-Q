// Known test vectors on the crypto blocks of MIST-Q, run by the core on the board.
#include <stdint.h>
#include <stddef.h>
#define REG(a) (*(volatile uint32_t *)(a))
#define PQC 0x40000000u
static void put(char c) { while (REG(0x10000004) & 1) ; REG(0x10000000) = (uint8_t)c; }
static void str(const char *s) { for (; *s; s++) { if (*s == '\n') put('\r'); put(*s); } }
static void num(uint32_t v) { char b[11]; int i = 10; b[10] = 0; do b[--i] = '0' + v % 10; while (v /= 10); str(b + i); }
static uint32_t now(void) { return REG(0x20000008); }
static int bad, run;
static void check(const char *n, int ok, uint32_t cyc) { run++; bad += !ok; str(n); str(ok ? ": correct, " : ": WRONG, "); num(cyc); str(" cycles with register access\n"); }

static int aes(const uint32_t *k, const uint32_t *p, const uint32_t *c, uint32_t *t) {
  uint32_t t0 = now(); int ok = 1; for (int i = 0; i < 4; i++) { REG(PQC + 0x300 + 4 * i) = k[i]; REG(PQC + 0x310 + 4 * i) = p[i]; }
  REG(PQC + 0x320) = 1; while (REG(PQC + 0x324) & 1) ;
  for (int i = 0; i < 4; i++) ok &= REG(PQC + 0x330 + 4 * i) == c[i]; *t = now() - t0; return ok; }
static int sha256(const char *m, uint32_t n, const uint32_t *h, uint32_t *t) {     // n < 56
  uint32_t w[16] = {0}; int ok = 1; for (uint32_t i = 0; i < n; i++) w[i / 4] |= (uint32_t)(uint8_t)m[i] << (24 - 8 * (i % 4)); w[n / 4] |= 0x80u << (24 - 8 * (n % 4)); w[15] = 8 * n;
  uint32_t t0 = now(); for (int i = 0; i < 16; i++) REG(PQC + 0x400 + 4 * i) = w[i]; REG(PQC + 0x440) = 1; while (REG(PQC + 0x444) & 1) ;
  for (int i = 0; i < 8; i++) ok &= REG(PQC + 0x450 + 4 * i) == h[i]; *t = now() - t0; return ok; }
static int sha3_256(const char *m, uint32_t n, const uint8_t *h, uint32_t *t) {    // n < 136
  uint32_t s[50] = {0}; int ok = 1; for (uint32_t i = 0; i < n; i++) s[i / 4] ^= (uint32_t)(uint8_t)m[i] << 8 * (i % 4); s[n / 4] ^= 6u << 8 * (n % 4); s[33] ^= 0x80000000u;
  uint32_t t0 = now(); for (int i = 0; i < 50; i++) REG(PQC + 0x100 + 4 * i) = s[i]; REG(PQC + 0x1D0) = 1; while (REG(PQC + 0x1D8) & 1) ;
  for (int i = 0; i < 8; i++) { uint32_t v = REG(PQC + 0x100 + 4 * i); for (int j = 0; j < 4; j++) ok &= (uint8_t)(v >> 8 * j) == h[4 * i + j]; } *t = now() - t0; return ok; }
// ML-KEM number theoretic transform of 256 coefficients (FIPS 203, algorithm 9): butterflies in hardware, and in software
#define Q 3329u
static uint16_t a[256], b[256];
static uint32_t zeta(uint32_t k) { uint32_t e = 0, z = 1; for (int i = 0; i < 7; i++) e |= (k >> i & 1) << (6 - i); while (e--) z = z * 17 % Q; return z; }
static int ntt(uint32_t *t) {
  uint32_t x = 1, k = 1, d = 0; for (int i = 0; i < 256; i++) { x = x * 1103515245u + 12345u; a[i] = b[i] = (x >> 16) % Q; }
  for (int l = 128; l >= 2; l /= 2) for (int s = 0; s < 256; s += 2 * l) { uint32_t z = zeta(k++), t0 = now(); REG(PQC + 0x210) = z;
      for (int j = s; j < s + l; j++) { REG(PQC + 0x200) = a[j]; REG(PQC + 0x208) = a[j + l]; a[j] = REG(PQC + 0x218); a[j + l] = REG(PQC + 0x220); } d += now() - t0;
      for (int j = s; j < s + l; j++) { uint32_t p = z * b[j + l] % Q, u = b[j]; b[j] = (u + p) % Q; b[j + l] = (u + Q - p) % Q; } }
  int ok = 1; for (int i = 0; i < 256; i++) ok &= a[i] == b[i]; *t = d; return ok; }

int main(void) {
  static const uint32_t k1[4] = {0x00010203, 0x04050607, 0x08090a0b, 0x0c0d0e0f}, p1[4] = {0x00112233, 0x44556677, 0x8899aabb, 0xccddeeff}, c1[4] = {0x69c4e0d8, 0x6a7b0430, 0xd8cdb780, 0x70b4c55a};
  static const uint32_t k2[4] = {0x2b7e1516, 0x28aed2a6, 0xabf71588, 0x09cf4f3c}, p2[4] = {0x6bc1bee2, 0x2e409f96, 0xe93d7e11, 0x7393172a}, c2[4] = {0x3ad77bb4, 0x0d7a3660, 0xa89ecaf3, 0x2466ef97};
  static const uint32_t s1[8] = {0xba7816bf, 0x8f01cfea, 0x414140de, 0x5dae2223, 0xb00361a3, 0x96177a9c, 0xb410ff61, 0xf20015ad}, s0[8] = {0xe3b0c442, 0x98fc1c14, 0x9afbf4c8, 0x996fb924, 0x27ae41e4, 0x649b934c, 0xa495991b, 0x7852b855};
  static const uint8_t h1[32] = {0x3a,0x98,0x5d,0xa7,0x4f,0xe2,0x25,0xb2,0x04,0x5c,0x17,0x2d,0x6b,0xd3,0x90,0xbd,0x85,0x5f,0x08,0x6e,0x3e,0x9d,0x52,0x5b,0x46,0xbf,0xe2,0x45,0x11,0x43,0x15,0x32},
                       h0[32] = {0xa7,0xff,0xc6,0xf8,0xbf,0x1e,0xd7,0x66,0x51,0xc1,0x47,0x56,0xa0,0x61,0xd6,0x62,0xf5,0x80,0xff,0x4d,0xe4,0x3b,0x49,0xfa,0x82,0xd8,0x0a,0x4b,0x80,0xf8,0x43,0x4a};
  uint32_t t; int ok; str("\nCrypto starts\n");
  ok = aes(k1, p1, c1, &t); check("AES-128, FIPS 197 example", ok, t);
  ok = aes(k2, p2, c2, &t); check("AES-128, SP 800-38A example", ok, t);
  ok = sha256("abc", 3, s1, &t); check("SHA-256 of \"abc\"", ok, t); ok = sha256("", 0, s0, &t); check("SHA-256 of an empty message", ok, t);
  ok = sha3_256("abc", 3, h1, &t); check("SHA3-256 of \"abc\"", ok, t); ok = sha3_256("", 0, h0, &t); check("SHA3-256 of an empty message", ok, t);
  ok = ntt(&t); check("ML-KEM NTT, 896 butterflies, against software", ok, t);
  if (!bad) str("Correct operation validated\n"); str("Crypto checks    : "); num(run - bad); str(" of "); num(run); str("\n");
  REG(0x20000000) = bad; for (;;) ; }

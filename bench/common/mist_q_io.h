/* ============================================================================
 * mist_q_io.h — Hardware I/O macros for MIST-Q bare-metal benchmarks.
 *
 * Hardware / CSR addresses used:
 *   0x2000_0000  tohost   — mailbox for simulation verdicts and timing
 *   0x1000_0000  PQC_BASE — post-quantum root-of-trust block
 *   CSR 0xB00    mcycle   — machine-mode cycle counter low 32 bits
 *   CSR 0xB80    mcycleh  — machine-mode cycle counter high 32 bits
 *   CSR 0xB02    minstret — machine-mode instruction counter low 32 bits
 * ============================================================================ */

#ifndef MIST_Q_IO_H
#define MIST_Q_IO_H

#include <stdint.h>

/* ---- tohost ---------------------------------------------------------------- */
#define TOHOST_ADDR  0x20000000UL
#define PQC_BASE     0x10000000UL

static inline void write_tohost(uint32_t val)
{
    volatile uint32_t* p = (volatile uint32_t*)TOHOST_ADDR;
    *p = val;
}

/* ---- 64-bit cycle counter ------------------------------------------------- */
static inline uint64_t read_mcycle64(void) {
    uint32_t lo, hi, hi_check;
    do {
        __asm__ volatile ("csrr %0, mcycleh" : "=r" (hi));
        __asm__ volatile ("csrr %0, mcycle"  : "=r" (lo));
        __asm__ volatile ("csrr %0, mcycleh" : "=r" (hi_check));
    } while (hi != hi_check);
    return ((uint64_t)hi << 32) | lo;
}

static inline uint32_t read_mcycle(void)
{
    uint32_t v;
    __asm__ volatile ("csrr %0, mcycle" : "=r"(v));
    return v;
}

static inline uint32_t read_minstret(void)
{
    uint32_t v;
    __asm__ volatile ("csrr %0, minstret" : "=r"(v));
    return v;
}

/* ---- side-channel cycle report (used by the CoreMark port) ---------------- */
static inline void report_cycles(uint64_t cycles)
{
    uint32_t hi = (uint32_t)(cycles >> 30) & 0x3FFFFFFFu;
    uint32_t lo = (uint32_t)(cycles)       & 0x3FFFFFFFu;
    write_tohost(0xC0000000u | hi);
    write_tohost(0x80000000u | lo);
}

#endif /* MIST_Q_IO_H */

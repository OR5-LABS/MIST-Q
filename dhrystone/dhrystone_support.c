#include "dhry.h"
#include <stddef.h>
#include <stdint.h>

/* Minimal bare-metal support for Dhrystone on MIST-Q (RV32IMAC) */

/* 1. Malloc replacement (Dhrystone only allocates two structs at the beginning) */
Rec_Type rec1, rec2;
void* malloc(size_t size) {
    static int alloc_count = 0;
    if (alloc_count == 0) { alloc_count++; return &rec1; }
    if (alloc_count == 1) { alloc_count++; return &rec2; }
    return NULL;
}

/*
 * 2. Timer and instruction counter functions using hardware CSRs.
 * MIST-ES in MIST-Q implements standard Zicsr: mcycle and minstret.
 */
static inline uint32_t get_mcycle(void) {
    uint32_t v;
    __asm__ volatile ("csrr %0, mcycle" : "=r"(v));
    return v;
}

static inline uint32_t get_minstret(void) {
    uint32_t v;
    __asm__ volatile ("csrr %0, minstret" : "=r"(v));
    return v;
}

long time(long* tloc) {
    uint32_t cycles = get_mcycle();
    if (tloc) *tloc = (long)cycles;
    return (long)cycles;
}

long insn(long* tloc) {
    uint32_t instret = get_minstret();
    if (tloc) *tloc = (long)instret;
    return (long)instret;
}

uint32_t read_minstret_val(void) {
    return get_minstret();
}

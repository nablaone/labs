// Helpers for RVV (vector extension) programs (introduced in experiment 05).
#ifndef LAB_RVV_H
#define LAB_RVV_H
#include <stdint.h>

// QEMU traps vector instructions until mstatus.VS (bits 10:9) is turned
// on. On Quark this is a SYSTEM instruction with rd=x0, so it does nothing.
static inline void vec_enable(void)
{
    __asm__ volatile("li t0, 0x200\n csrs mstatus, t0" ::: "t0");
}

#endif

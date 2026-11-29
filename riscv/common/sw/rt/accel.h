// The lab's matrix-vector accelerator (introduced in experiment 12,
// exp/12-pipe5-accel/rtl/accel.v): LANES parallel dot4 lanes, each with
// its own weight bank, memory mapped on the data bus.
//
// One START computes, for r < ROWS:
//     out[r] = sum_{c < COLS} s8(act[c]) * s8(W[r][c])      (int32, wraps)
// i.e. exactly the accumulator of exp 10's dot4 loop, so a matmul moved
// onto the accelerator gives bit-identical results.
//
// Register map (word accesses only):
//   ACCEL_BASE + 0x000  CTRL   write: start (ignored while busy, or if
//                               ROWS or COLS is 0); read: bit 0 = busy
//              + 0x004  WBASE  word offset of the matrix in every bank
//              + 0x008  ROWS   1 .. ACCEL_OUT_ROWS
//              + 0x00C  COLS   bytes, multiple of 4, <= 4*ACCEL_ACT_WORDS
//              + 0x010  LANES  read only
//              + 0x014  BANKW  read only: words per bank
//              + 0x018  BUSYC  read only: cycles spent busy since reset
//              + 0x400  ACT    activation words, 4 int8 each (write only)
//              + 0x1000 OUT    out[r] at + 4*r (read only)
//   ACCEL_WMEM + (k << 20) + 4*i   word i of bank k (write only)
// Writes while busy are ignored. A START keeps busy high for
// ceil(ROWS/LANES) * COLS/4 + 1 cycles.
//
// Weight layout: row r of a matrix goes to bank r % LANES, at words
// base + (r / LANES) * COLS/4 .. (accel_upload below). All lanes then read
// the same word address in the same cycle.
//
// On RISC-V the accel_rd/accel_wr accesses go to the hardware. Elsewhere
// (the host golden build) they go to a C model of the device with the
// same register-level behaviour, so the driver code is the same on both.
#ifndef LAB_ACCEL_H
#define LAB_ACCEL_H
#include <stdint.h>
#include "xops.h"

#define ACCEL_BASE      0x11000000u
#define ACCEL_CTRL      0x000u
#define ACCEL_WBASE     0x004u
#define ACCEL_ROWS      0x008u
#define ACCEL_COLS      0x00Cu
#define ACCEL_LANES     0x010u
#define ACCEL_BANKW     0x014u
#define ACCEL_BUSYC     0x018u
#define ACCEL_ACT       0x400u
#define ACCEL_OUT       0x1000u
#define ACCEL_WMEM      0x12000000u
#define ACCEL_ACT_WORDS 64
#define ACCEL_OUT_ROWS  1024

#if defined(__riscv)
static inline void accel_wr(uint32_t a, uint32_t v) { *(volatile uint32_t *)a = v; }
static inline uint32_t accel_rd(uint32_t a) { return *(volatile uint32_t *)a; }
#else
// ---- C model of the device (host builds)
#ifndef ACCEL_MODEL_LANES
#define ACCEL_MODEL_LANES 8
#endif
#define ACCEL_MODEL_BANKW (67584 / ACCEL_MODEL_LANES)
static struct {
    uint32_t wbase, rows, cols, busyc;
    uint32_t act[ACCEL_ACT_WORDS];
    uint32_t out[ACCEL_OUT_ROWS];
    uint32_t bank[ACCEL_MODEL_LANES][ACCEL_MODEL_BANKW];
} accel_m;

static void accel_model_start(void)
{
    uint32_t n = ACCEL_MODEL_LANES, c4 = accel_m.cols / 4;
    if (accel_m.rows == 0 || c4 == 0) return;
    uint32_t groups = (accel_m.rows + n - 1) / n;
    for (uint32_t g = 0; g < groups; g++)
        for (uint32_t k = 0; k < n; k++) {
            int32_t acc = 0;
            for (uint32_t c = 0; c < c4; c++)
                acc = xops_ref_dot4(acc, accel_m.act[c], accel_m.bank[k][accel_m.wbase + g * c4 + c]);
            if (g * n + k < ACCEL_OUT_ROWS) accel_m.out[g * n + k] = (uint32_t)acc;
        }
    accel_m.busyc += groups * c4 + 1;
}

static void accel_wr(uint32_t a, uint32_t v)
{
    if (a >= ACCEL_WMEM) {
        accel_m.bank[(a - ACCEL_WMEM) >> 20][((a - ACCEL_WMEM) & 0xfffff) >> 2] = v;
        return;
    }
    uint32_t o = a - ACCEL_BASE;
    if (o == ACCEL_CTRL) accel_model_start();
    else if (o == ACCEL_WBASE) accel_m.wbase = v;
    else if (o == ACCEL_ROWS) accel_m.rows = v;
    else if (o == ACCEL_COLS) accel_m.cols = v;
    else if (o >= ACCEL_ACT && o < ACCEL_ACT + 4 * ACCEL_ACT_WORDS) accel_m.act[(o - ACCEL_ACT) / 4] = v;
}

static uint32_t accel_rd(uint32_t a)
{
    uint32_t o = a - ACCEL_BASE;
    if (o >= ACCEL_OUT) return accel_m.out[(o - ACCEL_OUT) / 4];
    if (o == ACCEL_LANES) return ACCEL_MODEL_LANES;
    if (o == ACCEL_BANKW) return ACCEL_MODEL_BANKW;
    if (o == ACCEL_BUSYC) return accel_m.busyc;
    return 0;                                   // CTRL: never busy
}
#endif

// ---- driver (same code on host and target)

// Copy a rows x cols int8 matrix (row-major, 4-byte aligned, cols % 4 == 0)
// into the banks at word *next, and advance *next past it. Returns the
// matrix's base, or -1 if it doesn't fit.
static int32_t accel_upload(const int8_t *W, int rows, int cols, uint32_t *next)
{
    uint32_t n = accel_rd(ACCEL_BASE + ACCEL_LANES), c4 = (uint32_t)cols / 4;
    uint32_t base = *next, groups = ((uint32_t)rows + n - 1) / n;
    if (base + groups * c4 > accel_rd(ACCEL_BASE + ACCEL_BANKW)) return -1;
    for (int r = 0; r < rows; r++) {
        const uint32_t *src = (const uint32_t *)(W + r * cols);
        uint32_t dst = ACCEL_WMEM + ((r % n) << 20) + (base + (r / n) * c4) * 4;
        for (uint32_t c = 0; c < c4; c++) accel_wr(dst + 4 * c, src[c]);
    }
    *next = base + groups * c4;
    return (int32_t)base;
}

// Load the activation vector (cols int8, 4-byte aligned) and start the
// matrix at 'base'. Returns at once; the accelerator works on its own.
static inline void accel_start(uint32_t base, int rows, int cols, const int8_t *a)
{
    const uint32_t *src = (const uint32_t *)a;
    for (int c = 0; c < cols / 4; c++) accel_wr(ACCEL_BASE + ACCEL_ACT + 4 * c, src[c]);
    accel_wr(ACCEL_BASE + ACCEL_WBASE, base);
    accel_wr(ACCEL_BASE + ACCEL_ROWS, (uint32_t)rows);
    accel_wr(ACCEL_BASE + ACCEL_COLS, (uint32_t)cols);
    accel_wr(ACCEL_BASE + ACCEL_CTRL, 1);
}

static inline void accel_wait(void) { while (accel_rd(ACCEL_BASE + ACCEL_CTRL) & 1) ; }

static inline int32_t accel_out(int r) { return (int32_t)accel_rd(ACCEL_BASE + ACCEL_OUT + 4 * (uint32_t)r); }

#endif

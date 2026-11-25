// int8 inference benchmark: the inner loop of every dense/conv layer.
//
//   dot256      one dot product of two int8 vectors, N=256 (256 MACs)
//   dense16x64  y[16] = W[16][64] . x[64], int32 accumulators (1024 MACs)
//
// Plain C, no intrinsics: the compiler decides how to multiply. With
// -march=rv32i every a*b is a call to libgcc __mulsi3 (a shift-add loop);
// with Zmmul/M it is one 'mul'. Data comes from xorshift32 (no multiply),
// so generating it costs the same on every core.
//
// Expected values agree between QEMU and an independent Python model of
// the same generator and kernels (see LOG.md). Returns 0 on match.
#include "lib.h"

#define N   256
#define ROWS 16
#define COLS 64

#define EXPECT_DOT    0xffff73a1u
#define EXPECT_DENSE  0x1f8e0286u

static int8_t a[N], b[N];
static int8_t W[ROWS][COLS], x[COLS];
static int32_t y[ROWS];

static uint32_t rng = 0x12345678;
static int8_t rnd8(void)
{
    rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
    return (int8_t)rng;
}

// The kernel. An experiment can supply its own (e.g. using a custom
// instruction): define dot() with this signature, #define
// DOT8_CUSTOM_KERNEL, then #include "dot8/dot8.c". Everything else (data,
// checks, timing) stays identical, so the numbers are comparable.
#ifndef DOT8_CUSTOM_KERNEL
// noinline: keeps each kernel a separate, recognisable loop in prog.lst
__attribute__((noinline)) static int32_t dot(const int8_t *p, const int8_t *q, int n)
{
    int32_t acc = 0;
    for (int i = 0; i < n; i++)
        acc += p[i] * q[i];
    return acc;
}
#endif

__attribute__((noinline)) static void dense(void)
{
    for (int j = 0; j < ROWS; j++)
        y[j] = dot(W[j], x, COLS);
}

static void report(const char *name, uint32_t got, uint32_t want, uint32_t cycles)
{
    puts_(name); puts_(": result "); puthex(got);
    puts_(got == want ? " ok" : " WRONG, want "); if (got != want) puthex(want);
    puts_(", cycles "); puthex(cycles); putc_('\n');
}

int main(void)
{
    for (int i = 0; i < N; i++) { a[i] = rnd8(); b[i] = rnd8(); }
    for (int j = 0; j < ROWS; j++)
        for (int i = 0; i < COLS; i++) W[j][i] = rnd8();
    for (int i = 0; i < COLS; i++) x[i] = rnd8();

    uint32_t t0 = rdcycle();
    int32_t d = dot(a, b, N);
    uint32_t t1 = rdcycle();
    dense();
    uint32_t t2 = rdcycle();

    // checksum without multiply: rotate-xor-add
    uint32_t h = 0;
    for (int j = 0; j < ROWS; j++) h = ((h << 5) | (h >> 27)) ^ (uint32_t)y[j];

    report("dot256    ", (uint32_t)d, EXPECT_DOT, t1 - t0);
    report("dense16x64", h, EXPECT_DENSE, t2 - t1);
    return ((uint32_t)d != EXPECT_DOT) + (h != EXPECT_DENSE);
}

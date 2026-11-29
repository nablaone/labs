// The common dot8 benchmark with an RVV kernel (dot_rvv.S: vwmul +
// vwredsum). Data, checks and timing are identical to common/sw/dot8.
#include <stdint.h>

int32_t dot_rvv(const int8_t *p, const int8_t *q, int n);

__attribute__((noinline)) static int32_t dot(const int8_t *p, const int8_t *q, int n)
{
    return dot_rvv(p, q, n);
}

#define DOT8_CUSTOM_KERNEL
#include "dot8/dot8.c"

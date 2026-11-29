// The common dot8 benchmark with an RVV "vector MAC" kernel
// (dot_vmacc.S: vsext + vmacc, one reduction at the end).
#include <stdint.h>

int32_t dot_vmacc(const int8_t *p, const int8_t *q, int n);

__attribute__((noinline)) static int32_t dot(const int8_t *p, const int8_t *q, int n)
{
    return dot_vmacc(p, q, n);
}

#define DOT8_CUSTOM_KERNEL
#include "dot8/dot8.c"

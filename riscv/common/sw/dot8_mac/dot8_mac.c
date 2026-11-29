// The common dot8 benchmark with its kernel replaced by one that uses
// the lab's custom mac instruction (common/sw/rt/xmac.h). Data, checks and timing are identical
// to common/sw/dot8.
#include "xmac.h"
#include <stdint.h>

__attribute__((noinline)) static int32_t dot(const int8_t *p, const int8_t *q, int n)
{
    int32_t acc = 0;
    for (int i = 0; i < n; i++)
        acc = mac(acc, p[i], q[i]);
    return acc;
}

#define DOT8_CUSTOM_KERNEL
#include "dot8/dot8.c"

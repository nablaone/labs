// The lab's inference opcodes (introduced in experiment 10).
//
//   dot4  rd, rs1, rs2        custom-0 (0x0B), R-type, funct3=001
//         rd = rd + sum_{k=0..3} s8(rs1.byte[k]) * s8(rs2.byte[k])
//         Packed int8 dot product, accumulating into rd (like the P
//         extension's smaqa). Four MACs per instruction.
//
//   mulsr rd, rs1, rs2, rs3   custom-1 (0x2B), R4-type, funct3=000, funct2=00
//         p = (int64) rs1 * rs2            (signed x signed, 64-bit)
//         s = (int32) rs3                  (signed shift amount)
//         s <= 0:  r = p << -s             (0 if -s >= 64)
//         s >= 63: r = 0
//         else:    r = (p + 2^(s-1)) >> s  (arithmetic, round half up)
//         rd = r[31:0]
//         Fixed-point requantization in one instruction (TFLM's
//         MultiplyByQuantizedMultiplier without the 64-bit libcalls).
//
// xops_ref_* are the semantics in plain C. They are the host build's
// implementation and the reference for common/sw/xtest. On RISC-V,
// dot4()/mulsr() are the real instructions; elsewhere they are the
// reference.
#ifndef LAB_XOPS_H
#define LAB_XOPS_H
#include <stdint.h>

static inline int32_t xops_ref_dot4(int32_t acc, uint32_t a, uint32_t b)
{
    for (int k = 0; k < 4; k++)
        acc += (int32_t)(int8_t)(a >> (8 * k)) * (int32_t)(int8_t)(b >> (8 * k));
    return acc;
}

static inline int32_t xops_ref_mulsr(int32_t a, int32_t b, int32_t s)
{
    int64_t p = (int64_t)a * b;
    if (s <= 0) return -s >= 64 ? 0 : (int32_t)(uint32_t)((uint64_t)p << -s);
    if (s >= 63) return 0;
    return (int32_t)(uint32_t)((p + ((int64_t)1 << (s - 1))) >> s);
}

#if defined(__riscv)
__asm__(
    ".macro dot4 rd, rs1, rs2\n"
    "    .insn r 0x0B, 1, 0, \\rd, \\rs1, \\rs2\n"
    ".endm\n"
    ".macro mulsr rd, rs1, rs2, rs3\n"
    "    .insn r4 0x2B, 0, 0, \\rd, \\rs1, \\rs2, \\rs3\n"
    ".endm\n");

static inline int32_t dot4(int32_t acc, uint32_t a, uint32_t b)
{
    __asm__("dot4 %0, %1, %2" : "+r"(acc) : "r"(a), "r"(b));
    return acc;
}

static inline int32_t mulsr(int32_t a, int32_t b, int32_t s)
{
    int32_t r;
    __asm__("mulsr %0, %1, %2, %3" : "=r"(r) : "r"(a), "r"(b), "r"(s));
    return r;
}
#else
#define dot4  xops_ref_dot4
#define mulsr xops_ref_mulsr
#endif

#endif

// The lab's int4 dot-product opcodes (introduced in experiment 13), on
// top of dot4/mulsr (xops.h). All custom-0 (0x0B), R-type, accumulate
// into rd. A nibble k of a word is bits 4k+3..4k (nibble 0 = lowest), so
// packed int4 arrays keep element order: element 2j in the low nibble of
// byte j.
//
//   dot4w4l  rd, rs1, rs2   funct3=010
//            rd += sum_{k=0..3} s8(rs1.byte[k]) * s4(rs2.nib[k])
//   dot4w4h  rd, rs1, rs2   funct3=011
//            rd += sum_{k=0..3} s8(rs1.byte[k]) * s4(rs2.nib[k+4])
//            int8 activations x int4 weights (W4A8): one weight word
//            (8 weights) against two activation words, l then h.
//   dot8w4a4 rd, rs1, rs2   funct3=100
//            rd += sum_{k=0..7} s4(rs1.nib[k]) * s4(rs2.nib[k])
//            int4 x int4 (W4A4), 8 MACs per instruction.
//
// xops4_ref_* are the semantics in plain C (the host build's
// implementation and common/sw/x4test's reference).
#ifndef LAB_XOPS4_H
#define LAB_XOPS4_H
#include "xops.h"

static inline int32_t xops4_nib(uint32_t w, int k) { return (int32_t)(w << (28 - 4 * k)) >> 28; }

static inline int32_t xops4_ref_dot4w4l(int32_t acc, uint32_t a, uint32_t w)
{
    for (int k = 0; k < 4; k++) acc += (int32_t)(int8_t)(a >> (8 * k)) * xops4_nib(w, k);
    return acc;
}

static inline int32_t xops4_ref_dot4w4h(int32_t acc, uint32_t a, uint32_t w)
{
    for (int k = 0; k < 4; k++) acc += (int32_t)(int8_t)(a >> (8 * k)) * xops4_nib(w, k + 4);
    return acc;
}

static inline int32_t xops4_ref_dot8w4a4(int32_t acc, uint32_t a, uint32_t w)
{
    for (int k = 0; k < 8; k++) acc += xops4_nib(a, k) * xops4_nib(w, k);
    return acc;
}

#if defined(__riscv)
__asm__(
    ".macro dot4w4l rd, rs1, rs2\n"
    "    .insn r 0x0B, 2, 0, \\rd, \\rs1, \\rs2\n"
    ".endm\n"
    ".macro dot4w4h rd, rs1, rs2\n"
    "    .insn r 0x0B, 3, 0, \\rd, \\rs1, \\rs2\n"
    ".endm\n"
    ".macro dot8w4a4 rd, rs1, rs2\n"
    "    .insn r 0x0B, 4, 0, \\rd, \\rs1, \\rs2\n"
    ".endm\n");

static inline int32_t dot4w4l(int32_t acc, uint32_t a, uint32_t w)
{
    __asm__("dot4w4l %0, %1, %2" : "+r"(acc) : "r"(a), "r"(w));
    return acc;
}

static inline int32_t dot4w4h(int32_t acc, uint32_t a, uint32_t w)
{
    __asm__("dot4w4h %0, %1, %2" : "+r"(acc) : "r"(a), "r"(w));
    return acc;
}

static inline int32_t dot8w4a4(int32_t acc, uint32_t a, uint32_t w)
{
    __asm__("dot8w4a4 %0, %1, %2" : "+r"(acc) : "r"(a), "r"(w));
    return acc;
}
#else
#define dot4w4l  xops4_ref_dot4w4l
#define dot4w4h  xops4_ref_dot4w4h
#define dot8w4a4 xops4_ref_dot8w4a4
#endif

#endif

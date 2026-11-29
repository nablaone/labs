// The lab's custom MAC instruction (introduced in experiment 04).
//   mac rd, rs1, rs2    rd = rd + rs1 * rs2   custom-0, funct3=000
// The macro makes "mac a0, a1, a2" usable as a mnemonic in inline asm
// or .S files.
#ifndef LAB_XMAC_H
#define LAB_XMAC_H
#include <stdint.h>

__asm__(
    ".macro mac rd, rs1, rs2\n"
    "    .insn r 0x0B, 0, 0, \\rd, \\rs1, \\rs2\n"
    ".endm\n");

// "+r": acc is read and written by the same register, which is the
// whole point of the instruction.
static inline int32_t mac(int32_t acc, int32_t a, int32_t b)
{
    __asm__("mac %0, %1, %2" : "+r"(acc) : "r"(a), "r"(b));
    return acc;
}

#endif

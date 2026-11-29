# int32_t dot_vmacc(const int8_t *p, const int8_t *q, int n)
#
# int8 dot product as a "vector MAC": 32 int32 partial sums live in
# v8..v15 (e32, LMUL=8), and every pass does
#
#   vsext.vf4  int8 -> int32 for both inputs
#   vmacc.vv   acc[i] += p[i] * q[i]     (32 MACs, one instruction)
#
# and a single vredsum at the end folds the 32 partial sums.
# The last pass can be shorter than 32: "tu" (tail undisturbed) keeps the
# partial sums above vl. With "ta" the spec would allow the hardware to
# overwrite them, and the final reduction over all 32 would be wrong.
    .text
    .globl dot_vmacc
dot_vmacc:
    li      t0, 0x200
    csrs    mstatus, t0                 # vector unit on (QEMU), no-op on Quark
    vsetvli t1, zero, e32, m8, tu, mu   # t1 = VLMAX = 32
    vmv.v.i v8, 0                       # acc[0..32) = 0
    beqz    a2, 2f
1:  vsetvli t0, a2, e32, m8, tu, mu     # vl = min(n, 32)
    vle8.v  v4, (a0)                    # EEW=8, EMUL=2: v4..v5
    vle8.v  v6, (a1)                    # v6..v7
    vsext.vf4 v16, v4                   # -> int32, v16..v23
    vsext.vf4 v24, v6                   # -> int32, v24..v31
    vmacc.vv v8, v16, v24               # acc[i] += p[i]*q[i]
    add     a0, a0, t0
    add     a1, a1, t0
    sub     a2, a2, t0
    bnez    a2, 1b
2:  vsetvli zero, t1, e32, m8, tu, mu   # fold all 32 partial sums
    vmv.s.x v0, zero
    vredsum.vs v0, v8, v0
    vmv.x.s a0, v0
    ret

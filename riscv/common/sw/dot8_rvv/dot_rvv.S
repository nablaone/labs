# int32_t dot_rvv(const int8_t *p, const int8_t *q, int n)
#
# int8 dot product with the standard RVV widening ops, strip-mined:
# each pass handles up to 64 elements (e8, LMUL=4, VLEN=128).
#
#   vwmul.vv    64 x (int8 * int8) -> 64 x int16 (always fits: max 16384)
#   vwredsum.vs sum of those int16 + running int32 total in v24[0]
#
# The products have to be reduced every pass: accumulating them in int16
# (vwmacc) would overflow after two terms of -128*-128.
    .text
    .globl dot_rvv
dot_rvv:
    li      t0, 0x200
    csrs    mstatus, t0                 # vector unit on (QEMU), no-op on Quark
    vsetivli zero, 1, e32, m1, tu, mu
    vmv.s.x v24, zero                   # running total, v24[0] (e32)
    beqz    a2, 2f
1:  vsetvli t0, a2, e8, m4, tu, mu      # vl = min(n, 64)
    vle8.v  v4, (a0)                    # p[0..vl)  -> v4..v7
    vle8.v  v8, (a1)                    # q[0..vl)  -> v8..v11
    vwmul.vv v16, v4, v8                # int16 products -> v16..v23 (EMUL=8)
    vsetvli zero, t0, e16, m8, tu, mu
    vwredsum.vs v24, v16, v24           # v24[0] += sum(products)
    add     a0, a0, t0
    add     a1, a1, t0
    sub     a2, a2, t0
    bnez    a2, 1b
2:  vsetivli zero, 1, e32, m1, tu, mu
    vmv.x.s a0, v24
    ret

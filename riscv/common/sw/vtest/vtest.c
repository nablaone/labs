// Unit test for the lab's RVV subset (introduced in experiment 05). Every test runs a short
// vector sequence in inline asm and compares the result with plain C.
// The same binary runs on QEMU (-cpu rv32,v=true,vlen=128), which checks
// the test itself, and on the simulated core.
//
// Inline asm uses fixed vector registers. GCC 13 doesn't auto-vectorize,
// so it never allocates vector registers on its own.
// All tests use "tu, mu" (tail/mask undisturbed), so results are fully
// defined by the spec.
#include "lib.h"
#include "rvv.h"

static int fails, checks;

static void check(const char *name, uint32_t got, uint32_t want)
{
    checks++;
    if (got == want) return;
    fails++;
    puts_("FAIL "); puts_(name); puts_(" got "); puthex(got);
    puts_(" want "); puthex(want); putc_('\n');
}

static void check_bytes(const char *name, const uint8_t *got, const uint8_t *want, int n)
{
    for (int i = 0; i < n; i++)
        if (got[i] != want[i]) { check(name, got[i], want[i]); puts_("  at byte "); puthex(i); putc_('\n'); return; }
    check(name, 0, 0);
}

static uint32_t vsetvli_e8m1(uint32_t avl)  { uint32_t vl; __asm__ volatile("vsetvli %0, %1, e8, m1, tu, mu"  : "=r"(vl) : "r"(avl)); return vl; }
static uint32_t vsetvli_e16m1(uint32_t avl) { uint32_t vl; __asm__ volatile("vsetvli %0, %1, e16, m1, tu, mu" : "=r"(vl) : "r"(avl)); return vl; }
static uint32_t vsetvli_e32m1(uint32_t avl) { uint32_t vl; __asm__ volatile("vsetvli %0, %1, e32, m1, tu, mu" : "=r"(vl) : "r"(avl)); return vl; }
static uint32_t vsetvli_e8m4(uint32_t avl)  { uint32_t vl; __asm__ volatile("vsetvli %0, %1, e8, m4, tu, mu"  : "=r"(vl) : "r"(avl)); return vl; }
static uint32_t vsetvli_e32m8(uint32_t avl) { uint32_t vl; __asm__ volatile("vsetvli %0, %1, e32, m8, tu, mu" : "=r"(vl) : "r"(avl)); return vl; }

static void test_vsetvl(void)
{
    check("vsetvli e8m1 avl=5",    vsetvli_e8m1(5), 5);
    check("vsetvli e8m1 avl=100",  vsetvli_e8m1(100), 16);
    check("vsetvli e16m1 avl=100", vsetvli_e16m1(100), 8);
    check("vsetvli e32m1 avl=100", vsetvli_e32m1(100), 4);
    check("vsetvli e8m4 avl=1000", vsetvli_e8m4(1000), 64);
    check("vsetvli e32m8 avl=1000",vsetvli_e32m8(1000), 32);
    check("vsetvli e8m1 avl=0",    vsetvli_e8m1(0), 0);
    uint32_t vl;
    __asm__ volatile("vsetvli %0, zero, e16, m2, tu, mu" : "=r"(vl));   // rs1=x0: VLMAX
    check("vsetvli rs1=x0", vl, 16);
    __asm__ volatile("vsetivli %0, 3, e8, m1, tu, mu" : "=r"(vl));
    check("vsetivli 3", vl, 3);
}

// unit-stride load + store, unaligned on both sides, crossing a register
// boundary with LMUL=2; bytes outside the range must stay untouched
static void test_ldst(void)
{
    static uint8_t src[48], dst[48], want[48];
    for (int i = 0; i < 48; i++) { src[i] = (uint8_t)(i * 7 + 1); dst[i] = want[i] = 0xee; }

    for (int i = 0; i < 13; i++) want[3 + i] = src[1 + i];
    __asm__ volatile("vsetivli zero, 13, e8, m1, tu, mu\n"
                     "vle8.v v1, (%0)\n vse8.v v1, (%1)"
                     :: "r"(src + 1), "r"(dst + 3) : "memory");
    check_bytes("vle8/vse8 unaligned", dst, want, 48);

    for (int i = 0; i < 48; i++) dst[i] = want[i] = 0xee;
    for (int i = 0; i < 29; i++) want[4 + i] = src[i];
    __asm__ volatile("li t0, 29\n vsetvli zero, t0, e8, m2, tu, mu\n"
                     "vle8.v v2, (%0)\n vse8.v v2, (%1)"
                     :: "r"(src), "r"(dst + 4) : "t0", "memory");
    check_bytes("vle8/vse8 m2 aligned", dst, want, 48);

    static int16_t s16[8] = {1, -2, 300, -400, 5000, -6000, 32767, -32768}, d16[8];
    __asm__ volatile("vsetivli zero, 7, e16, m1, tu, mu\n"
                     "vle16.v v3, (%0)\n vse16.v v3, (%1)" :: "r"(s16), "r"(d16) : "memory");
    for (int i = 0; i < 7; i++) check("vle16/vse16", (uint16_t)d16[i], (uint16_t)s16[i]);
    check("vse16 tail", (uint16_t)d16[7], 0);

    static int32_t s32[3] = {0x12345678, -1, 0x7fffffff}, d32[3];
    __asm__ volatile("vsetivli zero, 3, e32, m1, tu, mu\n"
                     "vle32.v v4, (%0)\n vse32.v v4, (%1)" :: "r"(s32), "r"(d32) : "memory");
    for (int i = 0; i < 3; i++) check("vle32/vse32", (uint32_t)d32[i], (uint32_t)s32[i]);
}

static void test_add(void)
{
    static uint8_t a[16], b[16], r[16];
    for (int i = 0; i < 16; i++) { a[i] = (uint8_t)(i * 37 + 5); b[i] = (uint8_t)(200 - i * 11); }

    __asm__ volatile("vsetivli zero, 16, e8, m1, tu, mu\n vle8.v v1, (%0)\n vle8.v v2, (%1)\n"
                     "vadd.vv v3, v1, v2\n vse8.v v3, (%2)" :: "r"(a), "r"(b), "r"(r) : "memory");
    for (int i = 0; i < 16; i++) check("vadd.vv e8", r[i], (uint8_t)(a[i] + b[i]));

    __asm__ volatile("vsetivli zero, 16, e8, m1, tu, mu\n vle8.v v1, (%0)\n"
                     "vadd.vx v3, v1, %2\n vse8.v v3, (%1)" :: "r"(a), "r"(r), "r"(-3) : "memory");
    for (int i = 0; i < 16; i++) check("vadd.vx e8", r[i], (uint8_t)(a[i] - 3));

    __asm__ volatile("vsetivli zero, 16, e8, m1, tu, mu\n vle8.v v1, (%0)\n"
                     "vadd.vi v3, v1, -16\n vse8.v v3, (%1)" :: "r"(a), "r"(r) : "memory");
    for (int i = 0; i < 16; i++) check("vadd.vi e8", r[i], (uint8_t)(a[i] - 16));

    static int32_t x[4] = {0x7fffffff, -5, 100000, 0}, y[4] = {1, 5, -300000, 0}, z[4];
    __asm__ volatile("vsetivli zero, 4, e32, m1, tu, mu\n vle32.v v1, (%0)\n vle32.v v2, (%1)\n"
                     "vadd.vv v3, v1, v2\n vse32.v v3, (%2)" :: "r"(x), "r"(y), "r"(z) : "memory");
    for (int i = 0; i < 4; i++) check("vadd.vv e32", (uint32_t)z[i], (uint32_t)x[i] + (uint32_t)y[i]);
}

static void test_mul(void)
{
    static int16_t a[8] = {3, -7, 300, -300, 181, -32768, 1, 0}, b[8] = {5, 9, 300, 300, 181, -1, -1, 77}, r[8];
    __asm__ volatile("vsetivli zero, 8, e16, m1, tu, mu\n vle16.v v1, (%0)\n vle16.v v2, (%1)\n"
                     "vmul.vv v3, v1, v2\n vse16.v v3, (%2)" :: "r"(a), "r"(b), "r"(r) : "memory");
    for (int i = 0; i < 8; i++) check("vmul.vv e16", (uint16_t)r[i], (uint16_t)(a[i] * b[i]));

    static int32_t acc[4] = {10, -10, 1 << 30, 0}, p[4] = {1000, -1000, 1 << 15, 7}, q[4] = {2000, 3, 1 << 15, -7}, o[4];
    __asm__ volatile("vsetivli zero, 4, e32, m1, tu, mu\n vle32.v v1, (%0)\n vle32.v v2, (%1)\n"
                     "vle32.v v3, (%2)\n vmacc.vv v3, v1, v2\n vse32.v v3, (%3)"
                     :: "r"(p), "r"(q), "r"(acc), "r"(o) : "memory");
    for (int i = 0; i < 4; i++) check("vmacc.vv e32", (uint32_t)o[i], (uint32_t)(acc[i] + p[i] * q[i]));

    __asm__ volatile("vsetivli zero, 4, e32, m1, tu, mu\n vle32.v v2, (%0)\n"
                     "vle32.v v3, (%1)\n vmacc.vx v3, %3, v2\n vse32.v v3, (%2)"
                     :: "r"(q), "r"(acc), "r"(o), "r"(-3) : "memory");
    for (int i = 0; i < 4; i++) check("vmacc.vx e32", (uint32_t)o[i], (uint32_t)(acc[i] + -3 * q[i]));
}

static void test_widen(void)
{
    static int8_t a[16], b[16];
    static int16_t r[16], acc[16];
    for (int i = 0; i < 16; i++) { a[i] = (int8_t)(i * 29 - 128); b[i] = (int8_t)(127 - i * 17); acc[i] = (int16_t)(i * 100 - 800); }
    a[15] = -128; b[15] = -128;   // largest product, 16384

    __asm__ volatile("vsetivli zero, 16, e8, m1, tu, mu\n vle8.v v1, (%0)\n vle8.v v2, (%1)\n"
                     "vwmul.vv v4, v1, v2\n vse16.v v4, (%2)" :: "r"(a), "r"(b), "r"(r) : "memory");
    for (int i = 0; i < 16; i++) check("vwmul.vv e8->e16", (uint16_t)r[i], (uint16_t)(a[i] * b[i]));

    __asm__ volatile("vsetivli zero, 16, e8, m1, tu, mu\n vle8.v v1, (%0)\n"
                     "vwmul.vx v4, v1, %2\n vse16.v v4, (%1)" :: "r"(a), "r"(r), "r"(-100) : "memory");
    for (int i = 0; i < 16; i++) check("vwmul.vx e8->e16", (uint16_t)r[i], (uint16_t)(a[i] * -100));

    // the .vx scalar is truncated to SEW first: 300 at e8 is 44
    __asm__ volatile("vsetivli zero, 16, e8, m1, tu, mu\n vle8.v v1, (%0)\n"
                     "vwmul.vx v4, v1, %2\n vse16.v v4, (%1)" :: "r"(a), "r"(r), "r"(300) : "memory");
    for (int i = 0; i < 16; i++) check("vwmul.vx scalar truncated to SEW", (uint16_t)r[i], (uint16_t)(a[i] * (int8_t)300));

    // vwmacc: vd (e16) += vs1 (e8) * vs2 (e8); vle16 under e8 has EMUL=2
    __asm__ volatile("vsetivli zero, 16, e8, m1, tu, mu\n vle8.v v1, (%0)\n vle8.v v2, (%1)\n"
                     "vle16.v v4, (%2)\n vwmacc.vv v4, v1, v2\n vse16.v v4, (%3)"
                     :: "r"(a), "r"(b), "r"(acc), "r"(r) : "memory");
    for (int i = 0; i < 16; i++) check("vwmacc.vv e8->e16", (uint16_t)r[i], (uint16_t)(acc[i] + a[i] * b[i]));
}

static void test_ext(void)
{
    static int8_t a[16];
    static int16_t r16[16];
    static int32_t r32[16];
    for (int i = 0; i < 16; i++) a[i] = (int8_t)(i * 23 - 100);

    __asm__ volatile("vsetivli zero, 16, e16, m2, tu, mu\n vle8.v v1, (%0)\n"
                     "vsext.vf2 v4, v1\n vse16.v v4, (%1)" :: "r"(a), "r"(r16) : "memory");
    for (int i = 0; i < 16; i++) check("vsext.vf2", (uint16_t)r16[i], (uint16_t)(int16_t)a[i]);

    __asm__ volatile("vsetivli zero, 16, e32, m4, tu, mu\n vle8.v v1, (%0)\n"
                     "vsext.vf4 v8, v1\n vse32.v v8, (%1)" :: "r"(a), "r"(r32) : "memory");
    for (int i = 0; i < 16; i++) check("vsext.vf4", (uint32_t)r32[i], (uint32_t)(int32_t)a[i]);

    __asm__ volatile("vsetivli zero, 16, e32, m4, tu, mu\n vle8.v v1, (%0)\n"
                     "vzext.vf4 v8, v1\n vse32.v v8, (%1)" :: "r"(a), "r"(r32) : "memory");
    for (int i = 0; i < 16; i++) check("vzext.vf4", (uint32_t)r32[i], (uint32_t)(uint8_t)a[i]);
}

static void test_red(void)
{
    static int32_t x[7] = {1, -2, 3000, -40000, 500000, 0x7fffffff, 9};
    uint32_t r, want = 12345;
    for (int i = 0; i < 7; i++) want += (uint32_t)x[i];
    __asm__ volatile("vsetivli zero, 7, e32, m2, tu, mu\n vle32.v v2, (%1)\n"
                     "vmv.s.x v1, %2\n vredsum.vs v1, v2, v1\n vmv.x.s %0, v1"
                     : "=r"(r) : "r"(x), "r"(12345) : "memory");
    check("vredsum.vs e32", r, want);

    static int8_t b[13];
    int32_t w8 = -1000;
    for (int i = 0; i < 13; i++) { b[i] = (int8_t)(i * 41 - 128); w8 += b[i]; }
    __asm__ volatile("vsetivli zero, 1, e16, m1, tu, mu\n vmv.s.x v1, %2\n"
                     "vsetivli zero, 13, e8, m1, tu, mu\n vle8.v v2, (%1)\n"
                     "vwredsum.vs v3, v2, v1\n"
                     "vsetivli zero, 1, e16, m1, tu, mu\n vmv.x.s %0, v3"
                     : "=r"(r) : "r"(b), "r"(-1000) : "memory");
    check("vwredsum.vs e8->e16", r, (uint32_t)w8);

    static int16_t h[11];
    int32_t w16 = 70000;
    for (int i = 0; i < 11; i++) { h[i] = (int16_t)(i * 6007 - 30000); w16 += h[i]; }
    __asm__ volatile("vsetivli zero, 1, e32, m1, tu, mu\n vmv.s.x v1, %2\n"
                     "vsetivli zero, 11, e16, m2, tu, mu\n vle16.v v2, (%1)\n"
                     "vwredsum.vs v1, v2, v1\n"
                     "vsetivli zero, 1, e32, m1, tu, mu\n vmv.x.s %0, v1"
                     : "=r"(r) : "r"(h), "r"(70000) : "memory");
    check("vwredsum.vs e16->e32", r, (uint32_t)w16);
}

static void test_mv(void)
{
    static int16_t r16[8];
    static int8_t r8[12];
    static int32_t s32[3] = {7, -8, 9}, r32[3];
    for (int i = 0; i < 8; i++) r16[i] = 0x5555;
    for (int i = 0; i < 12; i++) r8[i] = 0x55;

    __asm__ volatile("vsetivli zero, 8, e16, m1, tu, mu\n vle16.v v5, (%0)\n"
                     "vsetivli zero, 5, e16, m1, tu, mu\n vmv.v.x v5, %1\n"
                     "vsetivli zero, 8, e16, m1, tu, mu\n vse16.v v5, (%0)" :: "r"(r16), "r"(-1234) : "memory");
    for (int i = 0; i < 8; i++) check("vmv.v.x e16 + tail", (uint16_t)r16[i], i < 5 ? (uint16_t)-1234 : 0x5555);

    __asm__ volatile("vsetivli zero, 9, e8, m1, tu, mu\n vmv.v.i v6, -5\n vse8.v v6, (%0)" :: "r"(r8) : "memory");
    for (int i = 0; i < 12; i++) check("vmv.v.i e8", (uint8_t)r8[i], i < 9 ? 0xfb : 0x55);

    __asm__ volatile("vsetivli zero, 3, e32, m1, tu, mu\n vle32.v v1, (%0)\n vmv.v.v v7, v1\n vse32.v v7, (%1)"
                     :: "r"(s32), "r"(r32) : "memory");
    for (int i = 0; i < 3; i++) check("vmv.v.v e32", (uint32_t)r32[i], (uint32_t)s32[i]);

    uint32_t r;
    __asm__ volatile("vsetivli zero, 4, e8, m1, tu, mu\n vmv.s.x v1, %1\n vmv.x.s %0, v1" : "=r"(r) : "r"(0x1ff));
    check("vmv.s.x/x.s e8 sign-extends", r, 0xffffffff);

    // vl=0: vadd must not write anything
    static uint8_t z[4] = {1, 2, 3, 4};
    __asm__ volatile("vsetivli zero, 4, e8, m1, tu, mu\n vle8.v v1, (%0)\n"
                     "vsetivli zero, 0, e8, m1, tu, mu\n vadd.vi v1, v1, 1\n"
                     "vsetivli zero, 4, e8, m1, tu, mu\n vse8.v v1, (%0)" :: "r"(z) : "memory");
    for (int i = 0; i < 4; i++) check("vl=0 no-op", z[i], (uint32_t)(i + 1));
}

int main(void)
{
    vec_enable();
    test_vsetvl();
    test_ldst();
    test_add();
    test_mul();
    test_widen();
    test_ext();
    test_red();
    test_mv();
    puts_("vtest: "); puthex(checks); puts_(" checks, "); puthex(fails); puts_(" failures\n");
    return fails;
}

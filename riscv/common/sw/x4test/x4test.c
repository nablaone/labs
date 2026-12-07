// Unit test and kernel benchmark for the int4 opcodes dot4w4l, dot4w4h
// and dot8w4a4 (common/sw/rt/xops4.h, exp 13+).
//
// Checks against the C reference semantics:
//   - edge nibbles/bytes (-8, 7, -128, 127, 0) in every lane
//   - pseudo-random operands, accumulator wrap-around
//   - pipeline hazards: the accumulator (rd, third read port) forwarded
//     from M and W, load-use on rs1, rs2 and the accumulator, and
//     back-to-back chains l -> h -> dot8 into one accumulator
// Benchmark: a 64 x 256 matrix-vector product, the same numbers four ways
//   int8 x int8 with dot4                       (exp 10's kernel)
//   int4 weights x int8, plain RV32 (unpack nibbles in C, mul)
//   int4 weights x int8 with dot4w4l/dot4w4h
//   int4 x int4 with dot8w4a4
// Every variant's result is checked against a plain C reference.
// Returns the number of failures.
#include "lib.h"
#include "xops4.h"

static int fails, checks;

static void check(const char *name, uint32_t got, uint32_t want)
{
    checks++;
    if (got == want) return;
    fails++;
    if (fails > 20) return;
    puts_("FAIL "); puts_(name); puts_(" got "); puthex(got);
    puts_(" want "); puthex(want); putc_('\n');
}

static void putdec(uint32_t v)
{
    char b[11]; int n = 0;
    do { b[n++] = (char)('0' + v % 10); v /= 10; } while (v);
    while (n) putc_(b[--n]);
}

static uint32_t rng = 0x2545f491;
static uint32_t rnd(void) { rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5; return rng; }

// ------------------------------------------------------------ benchmark data
#define R 64
#define C 256
static int8_t  W8[R * C] __attribute__((aligned(4)));        // int8 weights
static uint8_t W4[R * C / 2] __attribute__((aligned(4)));    // int4 weights, packed
static int8_t  A8[C] __attribute__((aligned(4)));            // int8 activations
static uint8_t A4[C / 2] __attribute__((aligned(4)));        // int4 activations, packed
static int32_t out[R], want[R];

static int8_t nib(const uint8_t *p, int i) { return (int8_t)((int8_t)(p[i / 2] << (i & 1 ? 0 : 4)) >> 4); }

__attribute__((noinline)) static void mv_dot4(void)
{
    for (int r = 0; r < R; r++) {
        const uint32_t *w = (const uint32_t *)(W8 + r * C), *a = (const uint32_t *)A8;
        int32_t acc = 0;
        for (int c = 0; c < C / 4; c++) acc = dot4(acc, a[c], w[c]);
        out[r] = acc;
    }
}

// int4 weights without the opcodes: what plain RV32 (+ Zmmul) has to do.
__attribute__((noinline)) static void mv_w4_soft(void)
{
    for (int r = 0; r < R; r++) {
        const uint8_t *w = W4 + r * C / 2;
        int32_t acc = 0;
        for (int c = 0; c < C; c += 2) {
            int32_t b = (int8_t)w[c / 2];
            acc += A8[c] * ((int32_t)(b << 28) >> 28) + A8[c + 1] * (b >> 4);
        }
        out[r] = acc;
    }
}

__attribute__((noinline)) static void mv_w4a8(void)
{
    for (int r = 0; r < R; r++) {
        const uint32_t *w = (const uint32_t *)(W4 + r * C / 2), *a = (const uint32_t *)A8;
        int32_t acc = 0;
        for (int c = 0; c < C / 8; c++) {
            uint32_t wv = w[c];
            acc = dot4w4l(acc, a[2 * c], wv);
            acc = dot4w4h(acc, a[2 * c + 1], wv);
        }
        out[r] = acc;
    }
}

__attribute__((noinline)) static void mv_w4a4(void)
{
    for (int r = 0; r < R; r++) {
        const uint32_t *w = (const uint32_t *)(W4 + r * C / 2), *a = (const uint32_t *)A4;
        int32_t acc = 0;
        for (int c = 0; c < C / 8; c++) acc = dot8w4a4(acc, a[c], w[c]);
        out[r] = acc;
    }
}

static void bench(const char *name, void (*f)(void))
{
    for (int r = 0; r < R; r++) out[r] = 0x5a5a5a5a;
    uint32_t t0 = rdcycle();
    f();
    uint32_t t = rdcycle() - t0;
    for (int r = 0; r < R; r++) check(name, (uint32_t)out[r], (uint32_t)want[r]);
    puts_("x4test: "); puts_(name); puts_(" "); putdec(t); puts_(" cycles, ");
    putdec(t * 100 / (R * C)); puts_(" cycles per 100 MACs\n");
}

int main(void)
{
    // ---- edges: every nibble/byte value class in every lane
    static const uint32_t ew[] = {0, 0x88888888, 0x77777777, 0x8f7f0f78, 0x12345678, 0xfedcba98,
                                  0x80000000, 0x00000007, 0xffffffff};
    static const uint32_t ea[] = {0, 0x80808080, 0x7f7f7f7f, 0x7f80ff01, 0x88888888, 0x77777777,
                                  0x12345678, 0xffffffff};
    for (unsigned i = 0; i < sizeof ea / sizeof ea[0]; i++)
        for (unsigned j = 0; j < sizeof ew / sizeof ew[0]; j++) {
            check("dot4w4l edge", (uint32_t)dot4w4l(1000, ea[i], ew[j]), (uint32_t)xops4_ref_dot4w4l(1000, ea[i], ew[j]));
            check("dot4w4h edge", (uint32_t)dot4w4h(1000, ea[i], ew[j]), (uint32_t)xops4_ref_dot4w4h(1000, ea[i], ew[j]));
            check("dot8w4a4 edge", (uint32_t)dot8w4a4(-1000, ea[i], ew[j]), (uint32_t)xops4_ref_dot8w4a4(-1000, ea[i], ew[j]));
        }
    // hand-computed anchors, independent of the C reference
    check("dot4w4l -128*-8 x4", (uint32_t)dot4w4l(0, 0x80808080, 0x00008888), 4096);
    check("dot4w4h uses nibbles 4-7", (uint32_t)dot4w4h(0, 0x01010101, 0x7777ffff), 28);
    check("dot8w4a4 -8*-8 x8", (uint32_t)dot8w4a4(0, 0x88888888, 0x88888888), 512);
    check("dot8w4a4 7*-8 x8", (uint32_t)dot8w4a4(5, 0x77777777, 0x88888888), (uint32_t)(5 - 448));
    check("dot8w4a4 wrap", (uint32_t)dot8w4a4(0x7fffffff, 0x11111111, 0x11111111), 0x80000007u);

    // ---- random
    for (int i = 0; i < 300; i++) {
        uint32_t a = rnd(), w = rnd(), c = rnd();
        check("dot4w4l rnd", (uint32_t)dot4w4l((int32_t)c, a, w), (uint32_t)xops4_ref_dot4w4l((int32_t)c, a, w));
        check("dot4w4h rnd", (uint32_t)dot4w4h((int32_t)c, a, w), (uint32_t)xops4_ref_dot4w4h((int32_t)c, a, w));
        check("dot8w4a4 rnd", (uint32_t)dot8w4a4((int32_t)c, a, w), (uint32_t)xops4_ref_dot8w4a4((int32_t)c, a, w));
    }

    // ---- pipeline hazards (accumulator = rd via the third read port)
    int32_t r;
    uint32_t t;
    __asm__ volatile("li %0, 100\n dot4w4l %0, %1, %2"                    // li -> acc (from M)
                     : "=&r"(r) : "r"(0x01010101), "r"(0x00001111));
    check("li -> dot4w4l acc", (uint32_t)r, 104);
    __asm__ volatile("li %0, 100\n nop\n dot4w4h %0, %1, %2"              // from W
                     : "=&r"(r) : "r"(0x01010101), "r"(0x22220000));
    check("li -> nop -> dot4w4h acc", (uint32_t)r, 108);
    __asm__ volatile("li %0, 100\n dot8w4a4 %0, %1, %2"
                     : "=&r"(r) : "r"(0x11111111), "r"(0x11111111));
    check("li -> dot8w4a4 acc", (uint32_t)r, 108);
    static volatile int32_t mem_acc = 1000;
    static volatile uint32_t mem_w = 0x77777777, mem_a = 0x02020202;
    __asm__ volatile("lw %0, 0(%3)\n dot4w4l %0, %1, %2"                  // load -> acc
                     : "=&r"(r) : "r"(0x01010101), "r"(0x00001111), "r"(&mem_acc) : "memory");
    check("lw -> dot4w4l acc", (uint32_t)r, 1004);
    r = 0;
    __asm__ volatile("lw %1, 0(%3)\n dot4w4h %0, %2, %1"                  // load -> rs2
                     : "+r"(r), "=&r"(t) : "r"(0x01010101), "r"(&mem_w) : "memory");
    check("lw -> dot4w4h rs2", (uint32_t)r, 28);
    r = 0;
    __asm__ volatile("lw %1, 0(%3)\n dot8w4a4 %0, %1, %2"                 // load -> rs1
                     : "+r"(r), "=&r"(t) : "r"(0x11111111), "r"(&mem_a) : "memory");
    check("lw -> dot8w4a4 rs1", (uint32_t)r, 8);               // nibbles 2,0,2,0,... x 1
    r = 1000;
    __asm__ volatile("lw %0, 0(%3)\n dot8w4a4 %0, %1, %2"                 // load -> acc, dot8
                     : "=&r"(r) : "r"(0x11111111), "r"(0x11111111), "r"(&mem_acc) : "memory");
    check("lw -> dot8w4a4 acc", (uint32_t)r, 1008);
    r = 0;                                                                // chain into one acc
    __asm__ volatile("dot4w4l %0, %1, %2\n dot4w4h %0, %1, %2\n dot8w4a4 %0, %3, %3\n dot4 %0, %1, %1"
                     : "+r"(r) : "r"(0x01010101), "r"(0x7777ffff), "r"(0x11111111));
    check("chain l -> h -> dot8 -> dot4", (uint32_t)r, (uint32_t)(-4 + 28 + 8 + 4));
    // the result of one op as the next one's rs1 and rs2
    __asm__ volatile("li %0, 0x11\n dot8w4a4 %0, %1, %1\n dot8w4a4 %0, %0, %0"
                     : "=&r"(r) : "r"(0x11111111));
    // 0x11 + 8 = 0x19: nibbles 9 (-7), 1 -> (-7)^2 + 1 = 50, + 0x19
    check("dot8w4a4 -> rs1, rs2", (uint32_t)r, 0x19 + 50);

    // ---- benchmark
    for (int i = 0; i < R * C; i++) {
        int v = (int)(rnd() % 15) - 7;                          // int4 range -7..7
        W8[i] = (int8_t)v;
        W4[i / 2] = (uint8_t)(i & 1 ? (W4[i / 2] & 0x0f) | (v << 4) : (v & 0x0f));
    }
    for (int i = 0; i < C; i++) {
        A8[i] = (int8_t)rnd();
        int v = (int)(rnd() % 15) - 7;
        A4[i / 2] = (uint8_t)(i & 1 ? (A4[i / 2] & 0x0f) | (v << 4) : (v & 0x0f));
    }
    for (int r2 = 0; r2 < R; r2++) {                            // reference: int8 acts
        int32_t acc = 0;
        for (int c = 0; c < C; c++) acc += A8[c] * nib(W4, r2 * C + c);
        want[r2] = acc;
        int32_t acc8 = 0;
        for (int c = 0; c < C; c++) acc8 += A8[c] * W8[r2 * C + c];
        check("W8 == W4 values", (uint32_t)acc8, (uint32_t)acc);
    }
    bench("int8 x int8 dot4      ", mv_dot4);
    bench("int4w x int8 plain C  ", mv_w4_soft);
    bench("int4w x int8 dot4w4l/h", mv_w4a8);
    for (int r2 = 0; r2 < R; r2++) {                            // reference: int4 acts
        int32_t acc = 0;
        for (int c = 0; c < C; c++) acc += nib(A4, c) * nib(W4, r2 * C + c);
        want[r2] = acc;
    }
    bench("int4 x int4 dot8w4a4  ", mv_w4a4);

    puts_("x4test: "); puthex(checks); puts_(" checks, "); puthex(fails); puts_(" failures\n");
    return fails;
}

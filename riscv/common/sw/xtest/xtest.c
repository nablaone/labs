// Unit test for the lab's inference opcodes dot4 and mulsr
// (common/sw/rt/xops.h), against their C reference semantics. Covers:
//   - edge values (all -128 / 127 lanes, accumulator wrap-around)
//   - mulsr shift amounts from -70 to 70 (left, right, the 63/64 limits)
//   - pseudo-random operands
//   - pipeline hazards on every operand, including the third one
//     (dot4's accumulator rd, mulsr's rs3): forwarding from M and W,
//     and load-use stalls
// Returns the number of failures.
#include "lib.h"
#include "xops.h"

static int fails, checks;

static void check(const char *name, uint32_t got, uint32_t want)
{
    checks++;
    if (got == want) return;
    fails++;
    puts_("FAIL "); puts_(name); puts_(" got "); puthex(got);
    puts_(" want "); puthex(want); putc_('\n');
}

static uint32_t rng = 0x2545f491;
static uint32_t rnd(void) { rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5; return rng; }

int main(void)
{
    // ---- dot4: edges
    static const uint32_t ev[] = {0, 0x01010101, 0x7f7f7f7f, 0x80808080, 0xffffffff,
                                  0x7f80ff01, 0x12345678, 0x80000000, 0x0000007f};
    int ne = sizeof ev / sizeof ev[0];
    for (int i = 0; i < ne; i++)
        for (int j = 0; j < ne; j++)
            check("dot4 edge", (uint32_t)dot4(1000, ev[i], ev[j]), (uint32_t)xops_ref_dot4(1000, ev[i], ev[j]));
    check("dot4 wrap", (uint32_t)dot4(0x7fffffff, 0x01010101, 0x01010101), 0x80000003u);

    // ---- dot4 / mulsr: random
    for (int i = 0; i < 200; i++) {
        uint32_t a = rnd(), b = rnd(), c = rnd();
        check("dot4 random", (uint32_t)dot4((int32_t)c, a, b), (uint32_t)xops_ref_dot4((int32_t)c, a, b));
        int32_t s = (int32_t)(rnd() % 141) - 70;
        check("mulsr random", (uint32_t)mulsr((int32_t)a, (int32_t)b, s),
              (uint32_t)xops_ref_mulsr((int32_t)a, (int32_t)b, s));
    }

    // ---- mulsr: every shift amount, signs, rounding ties
    static const int32_t mv[][2] = {{1, 1}, {-1, 1}, {3, 1}, {-3, 1}, {0x7fffffff, 0x7fffffff},
                                    {(int32_t)0x80000000, (int32_t)0x80000000}, {(int32_t)0x80000000, 0x7fffffff},
                                    {123456789, -987654}, {-5, 3}, {65536, 32768}};
    for (unsigned i = 0; i < sizeof mv / sizeof mv[0]; i++)
        for (int s = -70; s <= 70; s++)
            check("mulsr shift sweep", (uint32_t)mulsr(mv[i][0], mv[i][1], s),
                  (uint32_t)xops_ref_mulsr(mv[i][0], mv[i][1], s));
    check("mulsr s=INT_MIN", (uint32_t)mulsr(5, 7, (int32_t)0x80000000), 0);

    // ---- aliasing: dot4 rd == rs1 / rs2
    int32_t r = 0x01020304;
    __asm__("dot4 %0, %0, %1" : "+r"(r) : "r"(0x01010101));
    check("dot4 rd==rs1", (uint32_t)r, (uint32_t)xops_ref_dot4(0x01020304, 0x01020304, 0x01010101));

    // ---- pipeline hazards on dot4's accumulator (third operand = rd)
    r = 5;   // dot4 -> dot4 -> dot4 (forward from M)
    __asm__ volatile("dot4 %0, %1, %2\n dot4 %0, %1, %2\n dot4 %0, %1, %2"
                     : "+r"(r) : "r"(0x01020304), "r"(0x05060708));
    check("dot4 chain back to back", (uint32_t)r, 5 + 3 * (5 + 12 + 21 + 32));
    r = 5;   // dot4 -> nop -> dot4 (forward from W)
    __asm__ volatile("dot4 %0, %1, %2\n nop\n dot4 %0, %1, %2"
                     : "+r"(r) : "r"(0x01020304), "r"(0x05060708));
    check("dot4 chain one apart", (uint32_t)r, 5 + 2 * 70);
    static volatile int32_t mem_acc = 1000;
    static volatile uint32_t mem_w = 0x02020202;
    __asm__ volatile("lw %0, 0(%3)\n dot4 %0, %1, %2"          // load -> accumulator
                     : "=&r"(r) : "r"(0x01010101), "r"(0x03030303), "r"(&mem_acc) : "memory");
    check("lw -> dot4 accumulator", (uint32_t)r, 1000 + 12);
    uint32_t w;
    r = 7;
    __asm__ volatile("lw %1, 0(%3)\n dot4 %0, %2, %1"          // load -> rs2
                     : "+r"(r), "=&r"(w) : "r"(0x01010101), "r"(&mem_w) : "memory");
    check("lw -> dot4 operand", (uint32_t)r, 7 + 8);

    // ---- pipeline hazards on mulsr's rs3 (third operand = rs3, not rd)
    int32_t sh, out;
    __asm__ volatile("li %1, 4\n mulsr %0, %2, %3, %1"         // li -> rs3 (forward from M)
                     : "=&r"(out), "=&r"(sh) : "r"(1000), "r"(3));
    check("li -> mulsr rs3", (uint32_t)out, (uint32_t)xops_ref_mulsr(1000, 3, 4));
    __asm__ volatile("li %1, -3\n nop\n mulsr %0, %2, %3, %1"  // forward from W, left shift
                     : "=&r"(out), "=&r"(sh) : "r"(1000), "r"(3));
    check("li -> nop -> mulsr rs3", (uint32_t)out, 24000);
    static volatile int32_t mem_s = 10;
    __asm__ volatile("lw %1, 0(%4)\n mulsr %0, %2, %3, %1"     // load -> rs3 (load-use)
                     : "=&r"(out), "=&r"(sh) : "r"(123456), "r"(789), "r"(&mem_s) : "memory");
    check("lw -> mulsr rs3", (uint32_t)out, (uint32_t)xops_ref_mulsr(123456, 789, 10));
    // mulsr must NOT treat its rd field as a source: rd's old value is junk
    out = 0x55555555;
    __asm__ volatile("mulsr %0, %1, %2, %3" : "+r"(out) : "r"(-7), "r"(9), "r"(1));
    check("mulsr ignores old rd", (uint32_t)out, (uint32_t)xops_ref_mulsr(-7, 9, 1));
    // mulsr -> mulsr: result used as rs1 and as rs3 of the next
    __asm__ volatile("mulsr %0, %1, %2, %3\n mulsr %0, %0, %2, %0"
                     : "=&r"(out) : "r"(40), "r"(2), "r"(4));
    check("mulsr -> mulsr (rs1 and rs3)", (uint32_t)out, (uint32_t)xops_ref_mulsr(5, 2, 5));

    puts_("xtest: "); puthex(checks); puts_(" checks, "); puthex(fails); puts_(" failures\n");
    return fails;
}

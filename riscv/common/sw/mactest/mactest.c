// mac unit test. The reference is mul + add (Zmmul, already verified by
// multest). Covers:
//   - the multest operand pairs, with a non-zero starting accumulator
//   - wrap-around of the 32-bit accumulator
//   - aliasing: rd == rs1, rd == rs2, rs1 == rs2 == rd (the third read
//     port must return the old value of rd)
//   - mac x0, ... must leave x0 at zero
//   - pipeline hazards on the accumulator: mac->mac (forward from M),
//     mac->nop->mac (forward from W), addi->mac, lw->mac (load-use stall)
// Returns the number of failures.
#include "lib.h"
#include "multest/vectors.h"
#include "xmac.h"

static int fails;

static void check(const char *what, uint32_t got, uint32_t want)
{
    if (got == want) return;
    fails++;
    puts_("FAIL "); puts_(what); puts_(" got "); puthex(got);
    puts_(" want "); puthex(want); putc_('\n');
}

int main(void)
{
    unsigned n = sizeof vec / sizeof vec[0];
    uint32_t acc0 = 0x13579bdf;
    for (unsigned i = 0; i < n; i++) {
        uint32_t a = vec[i][0], b = vec[i][1];
        check("pair", (uint32_t)mac((int32_t)acc0, (int32_t)a, (int32_t)b), acc0 + vec[i][2]);
        acc0 = acc0 * 5 + 1;
    }

    check("wrap", (uint32_t)mac(0x7fffffff, 1, 1), 0x80000000u);

    int32_t x = 7, y = 3, r;
    r = x; __asm__("mac %0, %0, %1" : "+r"(r) : "r"(y));            // rd==rs1
    check("rd==rs1", (uint32_t)r, 7 + 7 * 3);
    r = y; __asm__("mac %0, %1, %0" : "+r"(r) : "r"(x));            // rd==rs2
    check("rd==rs2", (uint32_t)r, 3 + 7 * 3);
    r = x; __asm__("mac %0, %0, %0" : "+r"(r));                     // all three
    check("rd==rs1==rs2", (uint32_t)r, 7 + 7 * 7);

    uint32_t z;
    __asm__ volatile("mac x0, %1, %1\n mv %0, x0" : "=r"(z) : "r"(x));
    check("x0", z, 0);

    // Pipeline hazards on the accumulator (rd as a source). On a
    // multi-cycle core these are ordinary; on a pipelined one they need
    // forwarding into the third operand, or a stall.
    r = 1;   // mac -> mac -> mac: each needs the previous result (forward from M)
    __asm__ volatile("mac %0, %1, %2\n mac %0, %1, %2\n mac %0, %1, %2"
                     : "+r"(r) : "r"(x), "r"(y));
    check("mac chain, back to back", (uint32_t)r, 1 + 3 * 7 * 3);
    r = 1;   // mac -> nop -> mac (forward from W)
    __asm__ volatile("mac %0, %1, %2\n nop\n mac %0, %1, %2"
                     : "+r"(r) : "r"(x), "r"(y));
    check("mac chain, one apart", (uint32_t)r, 1 + 2 * 7 * 3);
    r = 1;   // add -> mac: an ALU result as accumulator (forward from M)
    __asm__ volatile("addi %0, %0, 100\n mac %0, %1, %2"
                     : "+r"(r) : "r"(x), "r"(y));
    check("addi -> mac", (uint32_t)r, 101 + 7 * 3);
    static volatile int32_t mem = 1000;
    __asm__ volatile("lw %0, 0(%3)\n mac %0, %1, %2"   // load -> mac (load-use)
                     : "=&r"(r) : "r"(x), "r"(y), "r"(&mem) : "memory");
    check("lw -> mac accumulator", (uint32_t)r, 1000 + 7 * 3);

    puts_("mactest: "); puthex(n + 9); puts_(" checks, ");
    puthex(fails); puts_(" failures\n");
    return fails;
}

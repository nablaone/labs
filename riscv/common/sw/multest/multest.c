// Zmmul unit test: mul, mulh, mulhsu, mulhu against vectors computed on
// the host (vectors.h). Returns the number of failures (0 = PASS).
//
// The instructions are written in inline asm with ".option arch, +zmmul",
// so this program builds even with -march=rv32i. It needs a core that
// really implements Zmmul (QEMU, exp 03+). On 01/02 Quark ignores funct7
// and runs these as add/sll/slt/sltu, so the test fails there, as it
// should.
#include "lib.h"
#include "vectors.h"

#define ZMMUL(op, a, b) ({ uint32_t r_; __asm__ volatile(  \
    ".option push\n.option arch, +zmmul\n"                   \
    op " %0, %1, %2\n.option pop" : "=r"(r_) : "r"(a), "r"(b)); r_; })

static int check(const char *name, uint32_t a, uint32_t b, uint32_t got, uint32_t want)
{
    if (got == want) return 0;
    puts_("FAIL "); puts_(name); putc_(' '); puthex(a); putc_(' '); puthex(b);
    puts_(" got "); puthex(got); puts_(" want "); puthex(want); putc_('\n');
    return 1;
}

int main(void)
{
    int fails = 0;
    unsigned n = sizeof vec / sizeof vec[0];
    for (unsigned i = 0; i < n; i++) {
        uint32_t a = vec[i][0], b = vec[i][1];
        fails += check("mul",    a, b, ZMMUL("mul",    a, b), vec[i][2]);
        fails += check("mulh",   a, b, ZMMUL("mulh",   a, b), vec[i][3]);
        fails += check("mulhsu", a, b, ZMMUL("mulhsu", a, b), vec[i][4]);
        fails += check("mulhu",  a, b, ZMMUL("mulhu",  a, b), vec[i][5]);
    }
    puts_("multest: "); puthex(n * 4); puts_(" checks, ");
    puthex(fails); puts_(" failures\n");
    return fails;
}

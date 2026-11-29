// Bare-metal driver: generate LLM_STEPS positions greedily from the
// prompt, print the story, check the token hash against the host golden
// run (gen/expect.h), and print a per-kernel cycle profile.
#include "lib.h"
#include "llm.h"
#ifndef LLM_EXPECT
#define LLM_EXPECT "gen/expect.h"
#endif
#include LLM_EXPECT

static void putdec(uint32_t v)
{
    char b[11]; int n = 0;
    do { b[n++] = (char)('0' + v % 10); v /= 10; } while (v);
    while (n) putc_(b[--n]);
}

int main(void)
{
    uint32_t hash = 2166136261u;          // FNV-1a over the token ids
    int tok = PROMPT[0], pos;
#ifdef LLM_ACCEL
    uint32_t u0 = rdcycle();
    if (llm_accel_init()) { puts_("[llm] the model does not fit the accelerator\n"); return 3; }
    puts_("[llm] weights uploaded to the accelerator in "); putdec(rdcycle() - u0);
    puts_(" cycles, "); putdec(accel_rd(ACCEL_BASE + ACCEL_LANES)); puts_(" lanes\n");
    uint32_t b0 = llm_accel_busy();
#endif
    uint32_t t0 = rdcycle();
    for (pos = 0; pos < LLM_STEPS; pos++) {
        int best = llm_forward(tok, pos);
        int next = pos + 1 < LLM_PROMPT_LEN ? PROMPT[pos + 1] : best;
        if (next == 1) break;
        puts_(llm_piece(tok, next));
        hash = (hash ^ (uint32_t)next) * 16777619u;
        tok = next;
    }
    uint32_t t1 = rdcycle();
    puts_("\n[llm] "); putdec(pos); puts_(" positions, "); putdec(t1 - t0);
    puts_(" cycles, "); putdec((t1 - t0) / (pos ? pos : 1)); puts_(" cycles/token\n");
    for (int k = 0; k < P_N; k++) {
        puts_("[llm]   "); puts_(llm_prof_name[k]); puts_(": "); putdec(llm_prof[k]);
        puts_(" ("); putdec((uint32_t)((uint64_t)llm_prof[k] * 100 / (t1 - t0))); puts_("%)\n");
    }
#ifdef LLM_ACCEL
    uint32_t busy = llm_accel_busy() - b0;
    puts_("[llm]   accelerator busy: "); putdec(busy);
    puts_(" ("); putdec((uint32_t)((uint64_t)busy * 100 / (t1 - t0))); puts_("%)\n");
#endif
    puts_("[llm] token hash "); puthex(hash);
    puts_(hash == LLM_EXPECT_HASH ? " matches host golden\n" : " DIFFERS from host golden\n");
    return hash != LLM_EXPECT_HASH;
}

// Interactive LLM: read a prompt line from the UART (the simulator's or
// QEMU's stdin), encode it on the target, stream the story to the UART,
// repeat. Ctrl-D (EOF) ends the session. The same file builds for the
// host with stdio (build/llm/llm_chat_host).
//
// No golden check here (the prompt is whatever you type); the batch
// program common/sw/llm is the regression test.
#include "llm/llm.c"
#include "llm/model_data.c"

#define CHAT_STEPS 128            // positions per story (<= LLM_CTX)

#if defined(__riscv)
#include "lib.h"
#define UART_RBR (*(volatile uint8_t *)0x10000000)
#define UART_LSR (*(volatile uint8_t *)0x10000005)
static int getch(void) { while (!(UART_LSR & 1)) ; return UART_RBR; }
static void out(const char *s) { puts_(s); }
static void outc(char c) { putc_(c); }
#else
#include <stdio.h>
static int getch(void) { int c = getchar(); return c == EOF ? 4 : c; }
static void out(const char *s) { fputs(s, stdout); fflush(stdout); }
static void outc(char c) { putchar(c); fflush(stdout); }
#endif

static void outdec(uint32_t v)
{
    char b[11]; int n = 0;
    do { b[n++] = (char)('0' + v % 10); v /= 10; } while (v);
    while (n) outc(b[--n]);
}

int main(void)
{
    static char line[200];
    static int toks[LLM_CTX];
    out("stories260K, integer-only. Type a story start, Enter; Ctrl-D quits.\n");
    for (;;) {
        out("> ");
        int n = 0, c;
        while ((c = getch()) != '\n' && c != '\r' && c != 4)
            if (n < (int)sizeof line - 1) line[n++] = (char)c;
        line[n] = 0;
        if (c == 4 && n == 0) { out("\n"); return 0; }

        int nt = llm_encode(line, toks, LLM_CTX);
        int tok = toks[0], pos;
        uint32_t t0 = now();
        for (pos = 0; pos < CHAT_STEPS; pos++) {
            int best = llm_forward(tok, pos);
            int next = pos + 1 < nt ? toks[pos + 1] : best;
            if (next == 1) break;              // BOS: the story ended
            out(llm_piece(tok, next));
            tok = next;
        }
        uint32_t t1 = now();
        out("\n");
        if (t1 != t0) {
            out("[llm] "); outdec(pos); out(" positions, ");
            outdec((t1 - t0) / (pos ? pos : 1)); out(" cycles/token\n");
        }
        if (c == 4) return 0;
    }
}

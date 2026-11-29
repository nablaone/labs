// Integer-only forward pass, mirroring llama2.c run.c forward().
//
// Number formats:
//   Q16   int32 with 16 fractional bits: residual stream, norm outputs,
//         q/k/v before quantization, attention scores, probabilities
//   act   int8 activations with a power-of-two scale: real = a * 2^s / 2^16
//         (s from the bit length of the max, so no division)
//   W     int8 per-row weights, row scale = M * 2^-E (M 31-bit)
//   KV    int8 per (layer, pos, kv head) with a power-of-two shift
//
// Matmul:  out_Q16[r] = (sum_c a[c] * W[r][c]) * M[r] >> (E[r] - s)
#include "llm.h"

uint32_t llm_prof[P_N];
const char *const llm_prof_name[P_N] = {"matmul", "attention", "rmsnorm", "rope", "ffn-nonlin", "quantize"};

#if defined(__riscv)
static inline uint32_t now(void) { uint32_t c; __asm__ volatile("rdcycle %0" : "=r"(c)); return c; }
#else
static inline uint32_t now(void) { return 0; }
#endif
#define PROF_BEGIN uint32_t t0_ = now()
#define PROF_END(k) llm_prof[k] += now() - t0_

// ---------------------------------------------------------------- helpers

// v * 2^-s with round-half-up; s < 0 shifts left
static inline int64_t shr(int64_t v, int s)
{
    if (s <= 0) return v << -s;
    if (s >= 63) return 0;
    return (v + ((int64_t)1 << (s - 1))) >> s;
}

static inline int bitlen(uint32_t m) { int b = 0; while (m) { b++; m >>= 1; } return b; }

static inline int8_t sat8(int64_t v) { return v > 127 ? 127 : v < -127 ? -127 : (int8_t)v; }

// Q16 vector -> int8 with power-of-two scale. Returns s (real = a*2^s/2^16).
static int quant(int8_t *a, const int32_t *v, int n)
{
    PROF_BEGIN;
    uint32_t m = 0;
    for (int i = 0; i < n; i++) { uint32_t x = v[i] < 0 ? -(uint32_t)v[i] : (uint32_t)v[i]; if (x > m) m = x; }
    int s = m ? bitlen(m) - 7 : 0;
    for (int i = 0; i < n; i++) a[i] = sat8(shr(v[i], s));
    PROF_END(P_QUANT);
    return s;
}

static uint32_t isqrt64(uint64_t v)
{
    uint64_t r = 0, bit = (uint64_t)1 << 62;
    while (bit > v) bit >>= 2;
    while (bit) {
        if (v >= r + bit) { v -= r + bit; r = (r >> 1) + bit; } else r >>= 1;
        bit >>= 2;
    }
    return (uint32_t)r;
}

// ---------------------------------------------------------------- kernels

// out[r] (Q16) = W[r] . a, for rows r0..r0+rows-1 of a stacked matrix
static void matmul(int32_t *out, const int8_t *a, int s, const int8_t *W,
                   const int32_t *M, const int8_t *E, int rows, int cols)
{
    PROF_BEGIN;
    for (int r = 0; r < rows; r++) {
        const int8_t *w = W + r * cols;
        int32_t acc = 0;
        for (int c = 0; c < cols; c++) acc += a[c] * w[c];
        out[r] = (int32_t)shr((int64_t)acc * M[r], E[r] - s);
    }
    PROF_END(P_MATMUL);
}

// o = g * x / rms(x), all Q16
static void rmsnorm(int32_t *o, const int32_t *x, const int32_t *g, int n)
{
    PROF_BEGIN;
    int64_t ss = 0;
    for (int i = 0; i < n; i++) ss += (int64_t)x[i] * x[i];          // Q32
    uint64_t mean = (uint64_t)(ss / n) + 42950;                       // + 1e-5 in Q32
    uint32_t r = isqrt64(mean);                                       // rms, Q16
    if (r == 0) r = 1;
    int64_t inv = ((int64_t)1 << 32) / r;                             // 1/rms, Q16
    for (int i = 0; i < n; i++) {
        int64_t y = shr((int64_t)x[i] * g[i], 16);                    // Q16
        o[i] = (int32_t)shr(y * inv, 16);
    }
    PROF_END(P_NORM);
}

// e^x for x <= 0, Q16 in and out: 2^(x*log2 e) with a 257-entry table
static int32_t exp_q16(int32_t x)
{
    int64_t y = -shr((int64_t)x * 94548, 16);                         // -x*log2(e) >= 0, Q16
    if (y >= (31 << 16)) return 0;
    int n = (int)(y >> 16), f = (int)(y & 0xffff);
    int i = f >> 8, fr = f & 0xff;
    int32_t v = EXP2_LUT[i] + (((EXP2_LUT[i + 1] - EXP2_LUT[i]) * fr) >> 8);
    return v >> n;
}

// sigmoid, Q16 in and out: table on [-8, 8] in steps of 1/16
static int32_t sigmoid_q16(int32_t x)
{
    if (x <= -(8 << 16)) return 0;
    if (x >= (8 << 16)) return 65536;
    int32_t u = x + (8 << 16);                                        // 0 .. 16<<16
    int i = u >> 12, fr = u & 0xfff;
    return SIGMOID_LUT[i] + (int32_t)(((int64_t)(SIGMOID_LUT[i + 1] - SIGMOID_LUT[i]) * fr) >> 12);
}

// ---------------------------------------------------------------- state

#define DIM LLM_DIM
#define HID LLM_HIDDEN
#define KVD LLM_KV_DIM
#define HS  LLM_HS
#define NKV LLM_N_KV

static int32_t x[DIM], xb[DIM], q[DIM], kq[KVD], vq[KVD], hb[HID], hb2[HID], logits[LLM_VOCAB];
static int32_t att[LLM_CTX];
static int8_t act[HID];
static int8_t kcache[LLM_N_LAYERS][LLM_CTX][KVD], vcache[LLM_N_LAYERS][LLM_CTX][KVD];
static int8_t kshift[LLM_N_LAYERS][LLM_CTX][NKV], vshift[LLM_N_LAYERS][LLM_CTX][NKV];

int llm_forward(int token, int pos)
{
    // embedding row -> Q16: e * M * 2^-E * 2^16
    for (int i = 0; i < DIM; i++)
        x[i] = (int32_t)shr((int64_t)W_emb[token * DIM + i] * M_emb[token], E_emb[token] - 16);

    for (int l = 0; l < LLM_N_LAYERS; l++) {
        rmsnorm(xb, x, G_rms_att + l * DIM, DIM);
        int s = quant(act, xb, DIM);
        matmul(q,  act, s, W_wq + l * DIM * DIM, M_wq + l * DIM, E_wq + l * DIM, DIM, DIM);
        matmul(kq, act, s, W_wk + l * KVD * DIM, M_wk + l * KVD, E_wk + l * KVD, KVD, DIM);
        matmul(vq, act, s, W_wv + l * KVD * DIM, M_wv + l * KVD, E_wv + l * KVD, KVD, DIM);

        {   // RoPE on q (all heads) and k (kv heads): Q16 x Q30
            PROF_BEGIN;
            for (int i = 0; i < DIM; i += 2) {
                int f = (i % HS) / 2;
                int64_t c = ROPE_COS[pos * (HS / 2) + f], sn = ROPE_SIN[pos * (HS / 2) + f];
                for (int v = 0; v < (i < KVD ? 2 : 1); v++) {
                    int32_t *vec = v == 0 ? q : kq;
                    int64_t v0 = vec[i], v1 = vec[i + 1];
                    vec[i]     = (int32_t)shr(v0 * c - v1 * sn, 30);
                    vec[i + 1] = (int32_t)shr(v0 * sn + v1 * c, 30);
                }
            }
            PROF_END(P_ROPE);
        }

        // store k, v into the cache, int8 per kv head
        for (int h = 0; h < NKV; h++) {
            kshift[l][pos][h] = (int8_t)quant(&kcache[l][pos][h * HS], &kq[h * HS], HS);
            vshift[l][pos][h] = (int8_t)quant(&vcache[l][pos][h * HS], &vq[h * HS], HS);
        }

        {   // attention, per head
            PROF_BEGIN;
            int kv_mul = LLM_N_HEADS / NKV;
            for (int h = 0; h < LLM_N_HEADS; h++) {
                int kh = h / kv_mul;
                int8_t qa[HS];
                int sq = quant(qa, &q[h * HS], HS);
                int32_t mx = INT32_MIN;
                for (int t = 0; t <= pos; t++) {
                    const int8_t *k = &kcache[l][t][kh * HS];
                    int32_t dot = 0;
                    for (int i = 0; i < HS; i++) dot += qa[i] * k[i];
                    // real = dot * 2^(sq+sk) / 2^32 / sqrt(hs); Q16 = that * 2^16
                    int32_t sc = (int32_t)shr((int64_t)dot * LLM_INV_SQRT_HS_Q30,
                                              30 + 16 - sq - kshift[l][t][kh]);
                    att[t] = sc;
                    if (sc > mx) mx = sc;
                }
                int64_t sum = 0;
                for (int t = 0; t <= pos; t++) { att[t] = exp_q16(att[t] - mx); sum += att[t]; }
                int64_t inv = ((int64_t)1 << 32) / sum;                // Q16
                int64_t o[HS] = {0};
                for (int t = 0; t <= pos; t++) {
                    int32_t p = (int32_t)shr(att[t] * inv, 16);         // Q16 probability
                    const int8_t *v = &vcache[l][t][kh * HS];
                    int sv = vshift[l][t][kh];
                    for (int i = 0; i < HS; i++) o[i] += shr((int64_t)p * v[i], -sv);
                }
                for (int i = 0; i < HS; i++) xb[h * HS + i] = (int32_t)shr(o[i], 16);
            }
            PROF_END(P_ATTN);
        }

        s = quant(act, xb, DIM);
        matmul(xb, act, s, W_wo + l * DIM * DIM, M_wo + l * DIM, E_wo + l * DIM, DIM, DIM);
        for (int i = 0; i < DIM; i++) x[i] += xb[i];

        rmsnorm(xb, x, G_rms_ffn + l * DIM, DIM);
        s = quant(act, xb, DIM);
        matmul(hb,  act, s, W_w1 + l * HID * DIM, M_w1 + l * HID, E_w1 + l * HID, HID, DIM);
        matmul(hb2, act, s, W_w3 + l * HID * DIM, M_w3 + l * HID, E_w3 + l * HID, HID, DIM);
        {   // SwiGLU: silu(h1) * h3
            PROF_BEGIN;
            for (int i = 0; i < HID; i++) {
                int64_t g = shr((int64_t)hb[i] * sigmoid_q16(hb[i]), 16);
                hb[i] = (int32_t)shr(g * hb2[i], 16);
            }
            PROF_END(P_FFN);
        }
        s = quant(act, hb, HID);
        matmul(xb, act, s, W_w2 + l * DIM * HID, M_w2 + l * DIM, E_w2 + l * DIM, DIM, HID);
        for (int i = 0; i < DIM; i++) x[i] += xb[i];
    }

    rmsnorm(x, x, G_rms_final, DIM);
    int s = quant(act, x, DIM);
    matmul(logits, act, s, W_emb, M_emb, E_emb, LLM_VOCAB, DIM);   // shared classifier

    int best = 0;
    for (int i = 1; i < LLM_VOCAB; i++) if (logits[i] > logits[best]) best = i;
    return best;
}

// ---------------------------------------------------------------- tokenizer

static int str_eq(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }

static int lookup(const char *s)
{
    for (int i = 0; i < LLM_VOCAB; i++)
        if (str_eq((const char *)&VOCAB_BLOB[VOCAB_OFF[i]], s)) return i;
    return -1;
}

int llm_encode(const char *text, int *toks, int max)
{
    int n = 0;
    char buf[64];
    toks[n++] = 1;                                       // BOS
    if (*text && n < max) toks[n++] = lookup(" ");       // dummy prefix space
    for (const char *c = text; *c && n < max; c++) {
        buf[0] = *c; buf[1] = 0;
        int id = lookup(buf);
        toks[n++] = id >= 0 ? id : (unsigned char)*c + 3; // byte fallback
    }
    for (;;) {                                           // greedy BPE merges
        int best = -1, best_i = -1, best_id = -1;
        for (int i = 1; i < n - 1; i++) {
            const char *a = (const char *)&VOCAB_BLOB[VOCAB_OFF[toks[i]]];
            const char *b = (const char *)&VOCAB_BLOB[VOCAB_OFF[toks[i + 1]]];
            int k = 0;
            while (*a && k < 62) buf[k++] = *a++;
            while (*b && k < 62) buf[k++] = *b++;
            buf[k] = 0;
            int id = lookup(buf);
            if (id >= 0 && SCORE_RANK[id] > best) { best = SCORE_RANK[id]; best_i = i; best_id = id; }
        }
        if (best_i < 0) break;
        toks[best_i] = best_id;
        for (int i = best_i + 1; i < n - 1; i++) toks[i] = toks[i + 1];
        n--;
    }
    return n;
}

#if defined(__riscv)
// No libc on the target: GCC emits calls to these for array initialisers
// and copy loops even with -ffreestanding.
void *memset(void *d, int c, unsigned long n)
{
    unsigned char *p = d;
    while (n--) *p++ = (unsigned char)c;
    return d;
}

void *memcpy(void *d, const void *s, unsigned long n)
{
    unsigned char *p = d;
    const unsigned char *q = s;
    while (n--) *p++ = *q++;
    return d;
}
#endif

const char *llm_piece(int prev, int tok)
{
    const char *p = (const char *)&VOCAB_BLOB[VOCAB_OFF[tok]];
    if (prev == 1 && p[0] == ' ') p++;
    // raw byte tokens "<0xHH>"
    if (p[0] == '<' && p[1] == '0' && p[2] == 'x' && p[5] == '>' && p[6] == 0) {
        static char b[2];
        int hi = p[3] <= '9' ? p[3] - '0' : (p[3] | 32) - 'a' + 10;
        int lo = p[4] <= '9' ? p[4] - '0' : (p[4] | 32) - 'a' + 10;
        b[0] = (char)(hi * 16 + lo); b[1] = 0;
        return b;
    }
    return p;
}

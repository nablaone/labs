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
//
// Build variants (all bit-exact between host and target):
//   default        experiment 09's code
//   LLM_FAST_SHR   64-bit shifts inlined via 32-bit halves instead of the
//                  non-inlined shr() + libgcc __ashldi3/__ashrdi3. Same
//                  results as the default.
//   LLM_XOPS       uses the lab's dot4 and mulsr instructions
//                  (common/sw/rt/xops.h; C reference on the host). Same
//                  results except attention p.v, which rounds per term to
//                  stay in 32 bits, so it has its own golden.
//   LLM_ACCEL      (needs LLM_XOPS) the matmuls run on the lab's
//                  memory-mapped accelerator (common/sw/rt/accel.h, exp 12;
//                  its C model on the host). The accumulators are the same
//                  as dot4's, so it shares LLM_XOPS's golden.
//   LLM_W4         (needs LLM_XOPS) the layer matrices (wq..w3) are int4
//                  (gen/model_w4.c), multiplied with int8 activations by
//                  dot4w4l/dot4w4h (common/sw/rt/xops4.h, exp 13). The
//                  embedding/classifier stay int8. Own golden.
//   LLM_W4A4       (with LLM_W4) the activations going into those matmuls
//                  are int4 too: dot8w4a4. Own golden.
#include "llm.h"
#ifdef LLM_XOPS
#include "xops.h"
#endif
#ifdef LLM_ACCEL
#ifndef LLM_XOPS
#error LLM_ACCEL needs LLM_XOPS
#endif
#include "accel.h"
#endif
#ifdef LLM_W4A4
#define LLM_W4
#endif
#ifdef LLM_W4
#ifndef LLM_XOPS
#error LLM_W4 needs LLM_XOPS
#endif
#include "xops4.h"
#include "gen/model_w4.h"
#endif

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
#ifndef LLM_FAST_SHR
static inline int64_t shr(int64_t v, int s)
{
    if (s <= 0) return v << -s;
    if (s >= 63) return 0;
    return (v + ((int64_t)1 << (s - 1))) >> s;
}
#else
// Same function, written so that RV32 never calls libgcc: a 64-bit value
// is two 32-bit halves, and a variable shift is a few 32-bit shifts.
#define LLM_INLINE static inline __attribute__((always_inline))
LLM_INLINE int64_t sll64(int64_t v, unsigned n)
{
    uint32_t lo = (uint32_t)v, hi = (uint32_t)((uint64_t)v >> 32);
    if (n >= 32) { hi = lo << (n - 32); lo = 0; }
    else if (n) { hi = (hi << n) | (lo >> (32 - n)); lo <<= n; }
    return (int64_t)(((uint64_t)hi << 32) | lo);
}
LLM_INLINE int64_t sra64(int64_t v, unsigned n)
{
    uint32_t lo = (uint32_t)v;
    int32_t hi = (int32_t)((uint64_t)v >> 32);
    if (n >= 32) { lo = (uint32_t)(hi >> (n - 32)); hi = hi >> 31; }
    else if (n) { lo = (lo >> n) | ((uint32_t)hi << (32 - n)); hi >>= n; }
    return (int64_t)(((uint64_t)(uint32_t)hi << 32) | lo);
}
LLM_INLINE int64_t shr(int64_t v, int s)
{
    if (s <= 0) return sll64(v, (unsigned)-s);
    if (s >= 63) return 0;
    return sra64(v + sll64(1, (unsigned)(s - 1)), (unsigned)s);
}
#endif

// requantize: (a * b) * 2^-s, rounded, low 32 bits
#ifdef LLM_XOPS
#define RQ(a, b, s) mulsr((a), (b), (s))
#else
#define RQ(a, b, s) ((int32_t)shr((int64_t)(a) * (b), (s)))
#endif

static inline int bitlen(uint32_t m) { int b = 0; while (m) { b++; m >>= 1; } return b; }

static inline int8_t sat8(int64_t v) { return v > 127 ? 127 : v < -127 ? -127 : (int8_t)v; }

#ifdef LLM_W4A4
static uint32_t act_gen;            // bumped by quant(): act may have changed
#endif

// Q16 vector -> int8 with power-of-two scale. Returns s (real = a*2^s/2^16).
static int quant(int8_t *a, const int32_t *v, int n)
{
    PROF_BEGIN;
#ifdef LLM_W4A4
    act_gen++;
#endif
    uint32_t m = 0;
    for (int i = 0; i < n; i++) { uint32_t x = v[i] < 0 ? -(uint32_t)v[i] : (uint32_t)v[i]; if (x > m) m = x; }
    int s = m ? bitlen(m) - 7 : 0;
    for (int i = 0; i < n; i++) a[i] = sat8(RQ(v[i], 1, s));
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

#ifdef LLM_ACCEL
// Every weight matrix is uploaded once (llm_accel_init) into the
// accelerator's banks. matmul() finds a matrix's base by its W pointer;
// the calls come in the same order every token, so a cursor that walks
// the table finds the next one at the first try.
#define ACC_MATS (LLM_N_LAYERS * 7 + 1)
static struct { const int8_t *W; uint32_t base; } acc_tab[ACC_MATS];
static int acc_n, acc_cur;

static int acc_add(const int8_t *W, int rows, int cols, uint32_t *next)
{
    int32_t b = accel_upload(W, rows, cols, next);
    if (b < 0) return -1;
    acc_tab[acc_n].W = W;
    acc_tab[acc_n++].base = (uint32_t)b;
    return 0;
}

int llm_accel_init(void)
{
    uint32_t next = 0;
    int e = 0;
    for (int l = 0; l < LLM_N_LAYERS; l++) {        // in llm_forward's call order
        e |= acc_add(W_wq + l * LLM_DIM * LLM_DIM, LLM_DIM, LLM_DIM, &next);
        e |= acc_add(W_wk + l * LLM_KV_DIM * LLM_DIM, LLM_KV_DIM, LLM_DIM, &next);
        e |= acc_add(W_wv + l * LLM_KV_DIM * LLM_DIM, LLM_KV_DIM, LLM_DIM, &next);
        e |= acc_add(W_wo + l * LLM_DIM * LLM_DIM, LLM_DIM, LLM_DIM, &next);
        e |= acc_add(W_w1 + l * LLM_HIDDEN * LLM_DIM, LLM_HIDDEN, LLM_DIM, &next);
        e |= acc_add(W_w3 + l * LLM_HIDDEN * LLM_DIM, LLM_HIDDEN, LLM_DIM, &next);
        e |= acc_add(W_w2 + l * LLM_DIM * LLM_HIDDEN, LLM_DIM, LLM_HIDDEN, &next);
    }
    e |= acc_add(W_emb, LLM_VOCAB, LLM_DIM, &next);   // shared classifier
    return e;
}

uint32_t llm_accel_busy(void) { return accel_rd(ACCEL_BASE + ACCEL_BUSYC); }

static int acc_find(const int8_t *W)
{
    for (int i = 0; i < acc_n; i++) {
        int j = acc_cur;
        if (++acc_cur == acc_n) acc_cur = 0;
        if (acc_tab[j].W == W) return (int)acc_tab[j].base;
    }
    return -1;
}
#endif

// out[r] (Q16) = W[r] . a, for rows r0..r0+rows-1 of a stacked matrix
static void matmul(int32_t *out, const int8_t *a, int s, const int8_t *W,
                   const int32_t *M, const int8_t *E, int rows, int cols)
{
    PROF_BEGIN;
#ifdef LLM_ACCEL
    int base = acc_find(W);
    if (base >= 0) {
        accel_start((uint32_t)base, rows, cols, a);
        accel_wait();                                 // v1: the CPU just polls
        for (int r = 0; r < rows; r++) out[r] = RQ(accel_out(r), M[r], E[r] - s);
        PROF_END(P_MATMUL);
        return;
    }
#endif
    for (int r = 0; r < rows; r++) {
        const int8_t *w = W + r * cols;
        int32_t acc = 0;
#ifdef LLM_XOPS
        // 4 MACs per instruction; a and w are 4-byte aligned, cols % 4 == 0
        for (int c = 0; c < cols; c += 4)
            acc = dot4(acc, *(const uint32_t *)(a + c), *(const uint32_t *)(w + c));
#else
        for (int c = 0; c < cols; c++) acc += a[c] * w[c];
#endif
        out[r] = RQ(acc, M[r], E[r] - s);
    }
    PROF_END(P_MATMUL);
}

#ifdef LLM_W4
// Bytes per row of an int4 matrix: rows are padded to whole words
// (8 elements), so cols = 172 (w2) has 22 words = 88 bytes.
#define W4_STRIDE(cols) (((cols) + 7) / 8 * 4)

#ifdef LLM_W4A4
// int4 copy of the activations: a8 (scale 2^s) -> round(a8 / 16), clamped
// to -7..7 (scale 2^(s+4)), packed 8 per word. Rebuilt only when quant()
// has run since the last time, so q/k/v (and w1/w3) share one copy.
static uint32_t act4[(LLM_HIDDEN + 7) / 8];
static uint32_t act4_gen = ~0u;
static void pack_act4(const int8_t *a, int cols)
{
    for (int i = 0; i < (cols + 7) / 8; i++) {
        uint32_t w = 0;
        for (int k = 0; k < 8; k++) {
            int v = (a[8 * i + k] + 8) >> 4;
            if (v > 7) v = 7;
            if (v < -7) v = -7;
            w |= (uint32_t)(v & 0xf) << (4 * k);
        }
        act4[i] = w;
    }
}
#endif

// out[r] (Q16) = W4[r] . a: int4 weights, per-row scale M * 2^-E
static void matmul4(int32_t *out, const int8_t *a, int s, const uint8_t *W,
                    const int32_t *M, const int8_t *E, int rows, int cols)
{
    PROF_BEGIN;
    int n = (cols + 7) / 8;                           // weight words per row
#ifdef LLM_W4A4
    if (act4_gen != act_gen) { pack_act4(a, cols); act4_gen = act_gen; }
    s += 4;
#endif
    for (int r = 0; r < rows; r++) {
        const uint32_t *w = (const uint32_t *)(W + r * W4_STRIDE(cols));
        int32_t acc = 0;
#ifdef LLM_W4A4
        for (int i = 0; i < n; i++) acc = dot8w4a4(acc, act4[i], w[i]);
#else
        const uint32_t *a32 = (const uint32_t *)a;   // padded with zeros to 8n
        for (int i = 0; i < n; i++) {
            uint32_t wv = w[i];
            acc = dot4w4l(acc, a32[2 * i], wv);
            acc = dot4w4h(acc, a32[2 * i + 1], wv);
        }
#endif
        out[r] = RQ(acc, M[r], E[r] - s);
    }
    PROF_END(P_MATMUL);
}
// a layer's matmul: int4 copy of matrix 'nm', layer l
#define LAYER_MM(out, s, nm, l, rows, cols) \
    matmul4(out, act, s, W4_##nm + (l) * (rows) * W4_STRIDE(cols), M4_##nm + (l) * (rows), \
            E4_##nm + (l) * (rows), rows, cols)
#else
#define LAYER_MM(out, s, nm, l, rows, cols) \
    matmul(out, act, s, W_##nm + (l) * (rows) * (cols), M_##nm + (l) * (rows), \
           E_##nm + (l) * (rows), rows, cols)
#endif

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
// int8 buffers are word aligned so dot4 can load them 4 bytes at a time
#ifdef LLM_W4
#define ACT_N ((HID + 7) / 8 * 8)   // int4 rows are padded to 8; the pad stays 0
#else
#define ACT_N HID
#endif
static int8_t act[ACT_N] __attribute__((aligned(4)));
static int8_t kcache[LLM_N_LAYERS][LLM_CTX][KVD] __attribute__((aligned(4)));
static int8_t vcache[LLM_N_LAYERS][LLM_CTX][KVD] __attribute__((aligned(4)));
static int8_t kshift[LLM_N_LAYERS][LLM_CTX][NKV], vshift[LLM_N_LAYERS][LLM_CTX][NKV];

int llm_forward(int token, int pos)
{
    // embedding row -> Q16: e * M * 2^-E * 2^16
    for (int i = 0; i < DIM; i++)
        x[i] = RQ(W_emb[token * DIM + i], M_emb[token], E_emb[token] - 16);

    for (int l = 0; l < LLM_N_LAYERS; l++) {
        rmsnorm(xb, x, G_rms_att + l * DIM, DIM);
        int s = quant(act, xb, DIM);
        LAYER_MM(q,  s, wq, l, DIM, DIM);
        LAYER_MM(kq, s, wk, l, KVD, DIM);
        LAYER_MM(vq, s, wv, l, KVD, DIM);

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
                int8_t qa[HS] __attribute__((aligned(4)));
                int sq = quant(qa, &q[h * HS], HS);
                int32_t mx = INT32_MIN;
                for (int t = 0; t <= pos; t++) {
                    const int8_t *k = &kcache[l][t][kh * HS];
                    int32_t dot = 0;
#ifdef LLM_XOPS
                    for (int i = 0; i < HS; i += 4)
                        dot = dot4(dot, *(const uint32_t *)(qa + i), *(const uint32_t *)(k + i));
#else
                    for (int i = 0; i < HS; i++) dot += qa[i] * k[i];
#endif
                    // real = dot * 2^(sq+sk) / 2^32 / sqrt(hs); Q16 = that * 2^16
                    int32_t sc = RQ(dot, LLM_INV_SQRT_HS_Q30, 30 + 16 - sq - kshift[l][t][kh]);
                    att[t] = sc;
                    if (sc > mx) mx = sc;
                }
                int64_t sum = 0;
                for (int t = 0; t <= pos; t++) { att[t] = exp_q16(att[t] - mx); sum += att[t]; }
                int64_t inv = ((int64_t)1 << 32) / sum;                // Q16
#ifdef LLM_XOPS
                // per-term rounding: each term is round(p * v * 2^sv / 2^16),
                // so the sum stays in 32 bits (sum >= 65536, so inv fits too)
                int32_t o[HS];
                for (int i = 0; i < HS; i++) o[i] = 0;
                for (int t = 0; t <= pos; t++) {
                    int32_t p = mulsr(att[t], (int32_t)inv, 16);       // Q16 probability
                    const int8_t *v = &vcache[l][t][kh * HS];
                    int sv = vshift[l][t][kh];
                    for (int i = 0; i < HS; i++) o[i] += mulsr(p, v[i], 16 - sv);
                }
                for (int i = 0; i < HS; i++) xb[h * HS + i] = o[i];
#else
                int64_t o[HS] = {0};
                for (int t = 0; t <= pos; t++) {
                    int32_t p = (int32_t)shr(att[t] * inv, 16);         // Q16 probability
                    const int8_t *v = &vcache[l][t][kh * HS];
                    int sv = vshift[l][t][kh];
                    for (int i = 0; i < HS; i++) o[i] += shr((int64_t)p * v[i], -sv);
                }
                for (int i = 0; i < HS; i++) xb[h * HS + i] = (int32_t)shr(o[i], 16);
#endif
            }
            PROF_END(P_ATTN);
        }

        s = quant(act, xb, DIM);
        LAYER_MM(xb, s, wo, l, DIM, DIM);
        for (int i = 0; i < DIM; i++) x[i] += xb[i];

        rmsnorm(xb, x, G_rms_ffn + l * DIM, DIM);
        s = quant(act, xb, DIM);
        LAYER_MM(hb,  s, w1, l, HID, DIM);
        LAYER_MM(hb2, s, w3, l, HID, DIM);
        {   // SwiGLU: silu(h1) * h3
            PROF_BEGIN;
            for (int i = 0; i < HID; i++) {
#ifdef LLM_XOPS
                int32_t g = mulsr(hb[i], sigmoid_q16(hb[i]), 16);
                hb[i] = mulsr(g, hb2[i], 16);
#else
                int64_t g = shr((int64_t)hb[i] * sigmoid_q16(hb[i]), 16);
                hb[i] = (int32_t)shr(g * hb2[i], 16);
#endif
            }
            PROF_END(P_FFN);
        }
        s = quant(act, hb, HID);
        LAYER_MM(xb, s, w2, l, DIM, HID);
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

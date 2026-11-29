// Integer-only llama2.c-style inference (stories260K family).
// Platform independent: builds for the host (golden) and bare-metal RV32.
// No floating point anywhere. See README.md for the number formats.
#ifndef LLM_H
#define LLM_H
#include <stdint.h>
#include "gen/model.h"

// One forward step: token at position pos. Returns the argmax token.
int llm_forward(int token, int pos);

// Decoded text of 'tok' following 'prev' (llama2.c decode rules).
const char *llm_piece(int prev, int tok);

// BOS + BPE encoding of text (llama2.c encode(), byte-wise lookups, the
// same algorithm as tools/export.py). Returns the token count (<= max).
int llm_encode(const char *text, int *toks, int max);

// Profile counters (cycles via rdcycle on RISC-V, 0 on the host).
enum { P_MATMUL, P_ATTN, P_NORM, P_ROPE, P_FFN, P_QUANT, P_N };
extern uint32_t llm_prof[P_N];
extern const char *const llm_prof_name[P_N];

#endif

// The batch LLM run (common/sw/llm) built with LLM_FAST_SHR: 64-bit
// shifts inlined instead of libgcc calls. Same results as llm (same
// golden, gen/expect.h); the difference is cycles only.
#define LLM_FAST_SHR
#include "llm/llm.c"
#include "llm/model_data.c"
#include "llm/main.c"

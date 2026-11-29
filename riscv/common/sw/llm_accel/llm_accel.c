// The batch LLM run with the matmuls on the lab's memory-mapped
// accelerator (common/sw/rt/accel.h, exp 12+), and dot4/mulsr for the
// rest, as llm_x. The accumulators are the same as llm_x's, so it shares
// its golden, gen/expect_x.h.
#define LLM_FAST_SHR
#define LLM_XOPS
#define LLM_ACCEL
#define LLM_EXPECT "gen/expect_x.h"
#include "llm/llm.c"
#include "llm/model_data.c"
#include "llm/main.c"

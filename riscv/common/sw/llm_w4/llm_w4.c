// The batch LLM run with int4 layer weights x int8 activations, using
// the exp 13 opcodes dot4w4l/dot4w4h (common/sw/rt/xops4.h), plus dot4
// (classifier) and mulsr as llm_x. Golden: gen/expect_w4.h.
#define LLM_FAST_SHR
#define LLM_XOPS
#define LLM_W4
#define LLM_EXPECT "gen/expect_w4.h"
#include "llm/llm.c"
#include "llm/model_data.c"
#include "llm/gen/model_w4.c"
#include "llm/main.c"

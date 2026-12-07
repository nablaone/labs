// The batch LLM run with int4 layer weights AND int4 activations in the
// layer matmuls, using the exp 13 opcode dot8w4a4 (common/sw/rt/xops4.h).
// Golden: gen/expect_w4a4.h.
#define LLM_FAST_SHR
#define LLM_XOPS
#define LLM_W4A4
#define LLM_EXPECT "gen/expect_w4a4.h"
#include "llm/llm.c"
#include "llm/model_data.c"
#include "llm/gen/model_w4.c"
#include "llm/main.c"

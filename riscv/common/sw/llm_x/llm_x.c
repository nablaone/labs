// The batch LLM run built with the lab's inference opcodes (dot4, mulsr;
// common/sw/rt/xops.h) plus LLM_FAST_SHR for the remaining 64-bit shifts.
// Needs a core with those opcodes (exp 10+). Its golden is
// gen/expect_x.h, from the host build with the C reference semantics.
#define LLM_FAST_SHR
#define LLM_XOPS
#define LLM_EXPECT "gen/expect_x.h"
#include "llm/llm.c"
#include "llm/model_data.c"
#include "llm/main.c"

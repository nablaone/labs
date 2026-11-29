// The exported model (int8 weights, tables, vocabulary). gen/ is created
// by "make llm-gen" from the downloaded stories260K checkpoint.
#if __has_include("gen/model.c")
#include "gen/model.c"
#else
#error "gen/model.c missing: run 'make llm-gen' first"
#endif

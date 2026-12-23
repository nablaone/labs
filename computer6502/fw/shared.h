/* What the two cores share: core 0 (FreeRTOS) writes, core 1 (display) reads.
 * No lock is needed: every variable has one writer, the 6502 writes bytes one
 * at a time and in order, and the byte that announces new data is written last. */
#ifndef SHARED_H
#define SHARED_H
#include <stdint.h>

/* Text for the screen: a ring. head: next free place (core 0 moves it), tail:
 * next character to draw (core 1 moves it). The indices wrap by themselves. */
extern volatile uint8_t scr_ring[ 256 ];
extern volatile uint8_t scr_head, scr_tail;

/* The time on the clock face. clk_seq changes after every new time. */
extern volatile uint8_t clk_h, clk_m, clk_s, clk_seq;

void display_main( void );      /* core 1's program */
#endif

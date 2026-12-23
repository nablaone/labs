/* What the display task gets from the others. No lock is needed for the ring:
 * every variable has one writer at a time, the 6502 writes bytes one at a time and
 * in order, and the byte that announces new data is written last. */
#ifndef SHARED_H
#define SHARED_H
#include <stdint.h>

/* Text for the screen: a ring. head: next free place (the console moves it), tail:
 * next character to draw (the display moves it). The indices wrap by themselves. */
extern volatile uint8_t scr_ring[ 256 ];
extern volatile uint8_t scr_head, scr_tail;

/* The time on the clock face, written in a critical section. clk_seq changes after
 * every new time. */
extern volatile uint8_t clk_h, clk_m, clk_s, clk_seq;

/* The display task is going to sleep: notify it after writing something. */
extern volatile uint8_t scr_sleeps;

void vDisplayTask( void * pv );
void display_flush( void );     /* only after a crash: draw what is in the ring */
#endif

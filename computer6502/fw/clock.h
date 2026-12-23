#ifndef CLOCK_H
#define CLOCK_H
#include <stdint.h>

typedef struct { uint8_t h, m, s; } daytime_t;

void vClockTask( void * pv );
void clock_get( daytime_t * t );
void clock_set( const daytime_t * t );
uint32_t clock_uptime( void );              /* seconds since the start */
#endif

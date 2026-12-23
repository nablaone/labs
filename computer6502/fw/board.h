/* The computer's board support. Any task may call these, on any core. */
#ifndef BOARD_H
#define BOARD_H
#include <stdint.h>
#include "FreeRTOS.h"
#include "task.h"

void board_init( void );                    /* call first in main() */
void board_reboot( void );

/* Console output, to the UART and the screen. '\n' new line, '\b' cursor left,
 * '\f' clear the screen. A con_puts is never mixed with another task's. */
void con_puts( const char * s );
void con_putc( char c );
void con_putu( uint32_t v );
void con_put2( uint8_t v );                 /* two digits: 07 */
void con_putx( uint16_t v, uint8_t digits );
void con_pad( const char * s, uint8_t width );      /* text, then spaces up to width */
void con_putur( uint32_t v, uint8_t width );        /* right-aligned */

/* The next character from the UART. Sleeps until there is one. Only one task
 * may call it: the one given to con_set_reader. */
char con_getc( void );
void con_set_reader( TaskHandle_t t );

void board_show_time( uint8_t h, uint8_t m, uint8_t s );    /* on the clock face */
uint32_t board_time_100us( void );          /* since power-on, in 100 us steps */
#endif

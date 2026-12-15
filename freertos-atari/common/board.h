/* Console for the lessons, written straight to the Atari's text screen
 * (40x24, from the OS's SAVMSC pointer) and copied to H1:LOG.TXT, a file on
 * the host through the emulator's H: device, which is how `make test` sees it.
 *
 * Row 0 is a status line in inverse video (con_status); rows 1-23 scroll.
 * Text uses columns 2-39, like the OS, because old TVs hide the edges. */
#ifndef BOARD_H
#define BOARD_H
#include <stdint.h>

#define CON_LEFT    2
#define CON_COLS    38          /* usable columns per line */
#define CON_BS      0x7E        /* ATASCII backspace (the Delete key) */

void board_init( void );                            /* call first in main() */

/* Output. Each call is atomic, so tasks can share the screen. */
void con_puts( const char * s );
void con_putc( char c );
void con_putu( uint32_t v );
void con_backspace( void );
void con_status( uint8_t col, const char * s );    /* row 0, inverse; col 0-39 */

/* Input, never blocks: the next character, or -1 if none. Reads
 * H1:INPUT.TXT while it lasts (make test), then the keyboard. Return gives
 * '\n', the Delete key CON_BS. */
int con_getc( void );

/* Formatting into a caller's buffer: right-aligned to width, returns buf. */
char * fmt_u( char * buf, uint32_t v, uint8_t width );
char * fmt_x( char * buf, uint16_t v, uint8_t digits );

/* The OS's 50 Hz frame counter (RTCLOK), for FreeRTOS run-time stats. */
uint32_t ulBoardRunTimeCounter( void );

/* Print PASS or FAIL, close the log, write H1:RESULT.TXT, stop. */
void lesson_done( int ok );

#endif

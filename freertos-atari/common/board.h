/* Console for the lessons: text goes to the screen and to H1:LOG.TXT, a file
 * on the host (the emulator's H: device), which is how `make test` sees it. */
#ifndef BOARD_H
#define BOARD_H
#include <stdint.h>

void board_init( void );            /* call first in main() */
void con_puts( const char * s );    /* atomic per call; safe from any task */
void con_putu( uint32_t v );

/* Print PASS or FAIL, close the log, write H1:RESULT.TXT, stop. */
void lesson_done( int ok );

#endif

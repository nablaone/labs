#include <stdio.h>
#include <conio.h>
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"

static FILE * pxLog;

void board_init( void )
{
    clrscr();
    pxLog = fopen( "H1:LOG.TXT", "w" );   /* NULL without an H: device: screen only */
}

/* conio and stdio keep static state, so all printing is one critical
 * section. H: is handled by the emulator itself, so this is quick. */
void con_puts( const char * s )
{
    const char * c;

    taskENTER_CRITICAL();
    for( c = s; *c; c++ )
    {
        if( *c == '\n' ) cputc( '\r' );    /* conio: \r = column 0, \n = next line */
        cputc( *c );
    }
    if( pxLog ) fputs( s, pxLog );
    taskEXIT_CRITICAL();
}

void con_putu( uint32_t v )
{
    char buf[ 11 ];
    char * p = buf + sizeof( buf ) - 1;
    *p = 0;
    do { *--p = ( char ) ( '0' + v % 10 ); v /= 10; } while( v );
    con_puts( p );
}

void lesson_done( int ok )
{
    FILE * f;

    con_puts( ok ? "PASS\n" : "FAIL\n" );
    taskDISABLE_INTERRUPTS();
    if( pxLog ) fclose( pxLog );
    f = fopen( "H1:RESULT.TXT", "w" );
    if( f ) { fputs( ok ? "PASS\n" : "FAIL\n", f ); fclose( f ); }
    for( ;; ) { }
}

/* Hooks enabled in FreeRTOSConfig.h */
void vAssertCalled( const char * file, int line )
{
    con_puts( "ASSERT " ); con_puts( file ); con_puts( ":" ); con_putu( line ); con_puts( "\n" );
    lesson_done( 0 );
}

void vApplicationMallocFailedHook( void )
{
    con_puts( "malloc failed\n" );
    lesson_done( 0 );
}

void vApplicationStackOverflowHook( TaskHandle_t t, char * name )
{
    ( void ) t;
    con_puts( "stack overflow: " ); con_puts( name ); con_puts( "\n" );
    lesson_done( 0 );
}

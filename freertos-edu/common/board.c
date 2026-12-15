/* Board support for QEMU 'virt', plus what a freestanding FreeRTOS build
 * needs from the C library and the application hooks the config enables. */
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"

void uart_putc( char c )
{
    while( ( UART0[ UART_LSR ] & UART_LSR_THRE ) == 0 ) { }
    UART0[ UART_THR ] = ( uint8_t ) c;
}

void uart_puts( const char * s )
{
    taskENTER_CRITICAL();   /* keep lines from different tasks from interleaving */
    while( *s ) { if( *s == '\n' ) uart_putc( '\r' ); uart_putc( *s++ ); }
    taskEXIT_CRITICAL();
}

void uart_putu( uint32_t v )
{
    char buf[ 11 ]; int i = 10; buf[ i ] = 0;
    do { buf[ --i ] = ( char ) ( '0' + v % 10 ); v /= 10; } while( v );
    uart_puts( &buf[ i ] );
}

void qemu_exit( uint32_t code )
{
    *TEST_DEVICE = ( code << 16 ) | ( code ? 0x3333 : 0x5555 );   /* 0x5555 = pass, 0x3333 = fail */
    for( ;; ) { }
}

void lesson_done( int ok )
{
    uart_puts( ok ? "PASS\n" : "FAIL\n" );
    qemu_exit( ok ? 0 : 1 );
}

/* Freestanding build: the kernel needs these from libc. */
void * memset( void * d, int c, size_t n ) { uint8_t * p = d; while( n-- ) *p++ = ( uint8_t ) c; return d; }
void * memcpy( void * d, const void * s, size_t n ) { uint8_t * p = d; const uint8_t * q = s; while( n-- ) *p++ = *q++; return d; }
int memcmp( const void * a, const void * b, size_t n ) { const uint8_t * p = a, * q = b; for( ; n; n--, p++, q++ ) if( *p != *q ) return *p - *q; return 0; }
size_t strlen( const char * s ) { size_t n = 0; while( s[ n ] ) n++; return n; }

/* Hooks enabled in FreeRTOSConfig.h. Each exits QEMU with its own code. */
void vAssertCalled( const char * file, int line )
{
    taskDISABLE_INTERRUPTS();
    uart_puts( "ASSERT " ); uart_puts( file ); uart_puts( ":" ); uart_putu( ( uint32_t ) line ); uart_puts( "\n" );
    qemu_exit( 2 );
}

void vApplicationMallocFailedHook( void )
{
    uart_puts( "malloc failed\n" );
    qemu_exit( 3 );
}

void vApplicationStackOverflowHook( TaskHandle_t t, char * name )
{
    ( void ) t;
    uart_puts( "stack overflow: " ); uart_puts( name ); uart_puts( "\n" );
    qemu_exit( 4 );
}

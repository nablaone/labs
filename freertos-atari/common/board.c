#include <stdio.h>
#include <string.h>
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"

/* OS locations (Atari 400/800 and XL/XE alike) */
#define SAVMSC      ( *( uint8_t ** ) 0x58 )            /* screen memory */
#define RTCLOK      ( ( volatile uint8_t * ) 0x12 )     /* 3-byte frame counter, big-endian */
#define SHFLOK      ( *( volatile uint8_t * ) 0x02BE )  /* caps lock */
#define CRSINH      ( *( volatile uint8_t * ) 0x02F0 )  /* hide the OS cursor */
#define CH          ( *( volatile uint8_t * ) 0x02FC )  /* last key code, $FF = none */

#define COLS        40
#define ROWS        24
#define TOP         1           /* first scrolling row; row 0 is the status line */

static uint8_t * scr;
static uint8_t col, row;
static FILE * pxLog;            /* NULL on a real machine: no H: device */
static FILE * pxIn;

/* ATASCII -> ANTIC screen code. Bit 7 (inverse video) passes through. */
static uint8_t to_screen( uint8_t c )
{
    uint8_t inv = c & 0x80;

    c &= 0x7F;
    if( c < 0x20 )      c += 0x40;
    else if( c < 0x60 ) c -= 0x20;
    return c | inv;
}

static uint8_t * cell( void )
{
    return scr + row * COLS + col;
}

static void newline( void )
{
    col = CON_LEFT;
    if( row < ROWS - 1 )
    {
        row++;
        return;
    }
    memmove( scr + TOP * COLS, scr + ( TOP + 1 ) * COLS, ( ROWS - 1 - TOP ) * COLS );
    memset( scr + ( ROWS - 1 ) * COLS, 0, COLS );
}

static void put( char c )
{
    if( c == '\n' )
    {
        newline();
        return;
    }
    *cell() = to_screen( c );
    if( ++col == COLS ) newline();
}

void board_init( void )
{
    uint8_t i;

    scr = SAVMSC;
    CRSINH = 1;                 /* we draw our own cursor */
    SHFLOK = 0;                 /* lower case by default */
    memset( scr, 0, COLS * ROWS );
    for( i = 0; i < COLS; i++ ) scr[ i ] = 0x80;   /* status line: inverse spaces */
    col = CON_LEFT;
    row = TOP;
    *cell() ^= 0x80;            /* cursor: an inverse cell */

    pxLog = fopen( "H1:LOG.TXT", "w" );
    pxIn = fopen( "H1:INPUT.TXT", "r" );
}

/* The screen, stdio and the OS's CIO keep static state, so each call is one
 * critical section. H: is handled by the emulator itself, so it is quick. */
void con_puts( const char * s )
{
    const char * c;

    taskENTER_CRITICAL();
    *cell() ^= 0x80;            /* cursor off */
    for( c = s; *c; c++ ) put( *c );
    *cell() ^= 0x80;            /* cursor on */
    if( pxLog ) fputs( s, pxLog );
    taskEXIT_CRITICAL();
}

void con_putc( char c )
{
    char s[ 2 ];

    s[ 0 ] = c;
    s[ 1 ] = 0;
    con_puts( s );
}

void con_putu( uint32_t v )
{
    char buf[ 11 ];

    con_puts( fmt_u( buf, v, 0 ) );
}

void con_backspace( void )
{
    taskENTER_CRITICAL();
    if( col > CON_LEFT )
    {
        *cell() ^= 0x80;
        col--;
        *cell() = 0x80;         /* blank + cursor */
    }
    taskEXIT_CRITICAL();
}

void con_status( uint8_t c, const char * s )
{
    uint8_t * p = scr + c;

    taskENTER_CRITICAL();
    while( *s && p < scr + COLS ) *p++ = to_screen( *s++ ) | 0x80;
    taskEXIT_CRITICAL();
}

/* Key code (bits 0-5 key, bit 6 shift, bit 7 control) -> ATASCII, lower case.
 * Our own table instead of the OS's K: handler: that one can wait for another
 * key (after CAPS or the Atari key), which inside a critical section, with the
 * keyboard IRQ masked, would freeze the machine. 0 = ignored key. */
static const char keys[ 64 ] =
{
    'l', 'j', ';', 0,   0,   'k', '+', '*', 'o', 0,   'p', 'u', '\n', 'i', '-', '=',
    'v', 0,   'c', 0,   0,   'b', 'x', 'z', '4', 0,   '3', '6', 0x1B, '5', '2', '1',
    ',', ' ', '.', 'n', 0,   'm', '/', 0,   'r', 0,   'e', 'y', 0x7F, 't', 'w', 'q',
    '9', 0,   '0', '7', CON_BS, '8', '<', '>', 'f', 'h', 'd', 0,   0,   'g', 's', 'a'
};
static const char shifted[ 64 ] =
{
    'L', 'J', ':', 0,   0,   'K', '\\', '^', 'O', 0,   'P', 'U', '\n', 'I', '_', '|',
    'V', 0,   'C', 0,   0,   'B', 'X', 'Z', '$', 0,   '#', '&', 0x1B, '%', '"', '!',
    '[', ' ', ']', 'N', 0,   'M', '?', 0,   'R', 0,   'E', 'Y', 0x7F, 'T', 'W', 'Q',
    '(', 0,   ')', '\'', CON_BS, '@', 0,   0,   'F', 'H', 'D', 0,   0,   'G', 'S', 'A'
};

int con_getc( void )
{
    int c = -1;
    uint8_t k;

    taskENTER_CRITICAL();
    if( pxIn )
    {
        c = fgetc( pxIn );
        if( c == EOF )
        {
            fclose( pxIn );     /* script done: the keyboard from now on */
            pxIn = NULL;
            c = -1;
        }
    }
    else if( ( k = CH ) != 0xFF )
    {
        CH = 0xFF;              /* taken (the OS's VBI writes it again for auto-repeat) */
        if( ( k & 0x80 ) == 0 )
        {
            c = ( ( k & 0x40 ) ? shifted : keys )[ k & 0x3F ];
            if( c == 0 ) c = -1;
        }
    }
    taskEXIT_CRITICAL();
    return c;
}

char * fmt_u( char * buf, uint32_t v, uint8_t width )
{
    char tmp[ 11 ];
    uint8_t n = 0, i = 0;

    do { tmp[ n++ ] = ( char ) ( '0' + v % 10 ); v /= 10; } while( v );
    while( n + i < width ) buf[ i++ ] = ' ';
    while( n ) buf[ i++ ] = tmp[ --n ];
    buf[ i ] = 0;
    return buf;
}

char * fmt_x( char * buf, uint16_t v, uint8_t digits )
{
    static const char hex[] = "0123456789abcdef";
    uint8_t i;

    for( i = digits; i > 0; i-- )
    {
        buf[ i - 1 ] = hex[ v & 15 ];
        v >>= 4;
    }
    buf[ digits ] = 0;
    return buf;
}

uint32_t ulBoardRunTimeCounter( void )
{
    uint8_t hi, mid, lo;

    /* The VBI (an NMI, not stopped by sei) may tick between the byte reads:
     * read again until the low byte didn't change underneath. */
    do
    {
        lo = RTCLOK[ 2 ];
        mid = RTCLOK[ 1 ];
        hi = RTCLOK[ 0 ];
    } while( lo != RTCLOK[ 2 ] );

    return ( ( uint32_t ) hi << 16 ) | ( ( uint16_t ) mid << 8 ) | lo;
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

/* The shell task: reads lines from the UART and runs commands. To add one:
 * write a function that takes the rest of the line, and put it in `commands`. */
#include <string.h>
#include "FreeRTOS.h"
#include "task.h"
#include "hw.h"
#include "board.h"
#include "clock.h"
#include "shell.h"
#include "sd.h"

#define LINE_MAX    37                      /* with the prompt, one row of the screen */
#define MAX_TASKS   8

/* ---- reading arguments ------------------------------------------------------------ */

/* A decimal number at *p, up to max. Moves *p behind it. 0xFF: not a number. */
static uint8_t number( const char ** p, uint8_t max )
{
    const char * s = *p;
    uint16_t v = 0;

    if( *s < '0' || *s > '9' ) return 0xFF;
    while( *s >= '0' && *s <= '9' )
    {
        v = v * 10 + ( *s++ - '0' );
        if( v > max ) return 0xFF;
    }
    *p = s;
    return ( uint8_t ) v;
}

/* ---- the commands ------------------------------------------------------------------- */

static void cmd_help( const char * arg );

static void cmd_time( const char * arg )
{
    daytime_t t;

    if( *arg )
    {
        t.s = 0;
        if( ( t.h = number( &arg, 23 ) ) == 0xFF || *arg++ != ':' ||
            ( t.m = number( &arg, 59 ) ) == 0xFF ||
            ( *arg == ':' && ( ++arg, ( t.s = number( &arg, 59 ) ) == 0xFF ) ) || *arg )
        {
            con_puts( "time HH:MM[:SS]\n" );
            return;
        }
        clock_set( &t );
    }
    clock_get( &t );
    con_put2( t.h ); con_putc( ':' );
    con_put2( t.m ); con_putc( ':' );
    con_put2( t.s ); con_putc( '\n' );
}

static void cmd_uptime( const char * arg )
{
    ( void ) arg;
    con_putu( clock_uptime() ); con_puts( " s\n" );
}

static TaskStatus_t st[ MAX_TASKS ];        /* static: too big for the stack */

static void cmd_tasks( const char * arg )
{
    static const char * const state[] = { "run", "rdy", "blk", "sus", "del", "?" };
    static const char * const run[] = { "run0", "run1" };       /* on which core */
    UBaseType_t i, n = uxTaskGetSystemState( st, MAX_TASKS, NULL );
    ( void ) arg;

    con_puts( "name    state prio free stack\n" );
    for( i = 0; i < n; i++ )
    {
        con_pad( st[ i ].pcTaskName, 8 );
        if( st[ i ].xHandle == xTaskGetCurrentTaskHandleForCore( 0 ) )      con_pad( run[ 0 ], 5 );
        else if( st[ i ].xHandle == xTaskGetCurrentTaskHandleForCore( 1 ) ) con_pad( run[ 1 ], 5 );
        else con_pad( state[ st[ i ].eCurrentState ], 5 );
        con_putur( st[ i ].uxCurrentPriority, 5 );
        con_putur( st[ i ].usStackHighWaterMark, 11 );
        con_putc( '\n' );
    }
}

static void cmd_top( const char * arg )
{
    uint32_t total;
    UBaseType_t i, n = uxTaskGetSystemState( st, MAX_TASKS, &total );
    ( void ) arg;

    total /= 100;                           /* so that dividing by it gives percent */
    if( total == 0 ) total = 1;
    con_puts( "name     cpu%    ms\n" );           /* 100 % = one core */
    for( i = 0; i < n; i++ )
    {
        con_pad( st[ i ].pcTaskName, 8 );
        con_putur( st[ i ].ulRunTimeCounter / total, 5 );
        con_putur( st[ i ].ulRunTimeCounter / 10, 9 );
        con_putc( '\n' );
    }
}

static void cmd_heap( const char * arg )
{
    ( void ) arg;
    con_puts( "size " );       con_putu( configTOTAL_HEAP_SIZE );
    con_puts( ", free " );     con_putu( xPortGetFreeHeapSize() );
    con_puts( ", min free " ); con_putu( xPortGetMinimumEverFreeHeapSize() );
    con_putc( '\n' );
}

static void cmd_mem( const char * arg )
{
    uint16_t a = 0;
    uint8_t r, i, b[ 8 ];
    char c = *arg;

    if( c == 0 ) { con_puts( "mem HEXADDR\n" ); return; }
    for( ; ( c = *arg ) != 0; arg++ )
    {
        if( c >= 'a' ) c -= 'a' - 'A';
        if( c >= '0' && c <= '9' )      c -= '0';
        else if( c >= 'A' && c <= 'F' ) c -= 'A' - 10;
        else { con_puts( "mem HEXADDR\n" ); return; }
        a = ( a << 4 ) | c;
    }
    if( a >= 0xF000 - 63 && a < 0xF800 )
    {
        con_puts( "I/O registers: reading has effects\n" );
        return;
    }
    for( r = 0; r < 8; r++ )
    {
        con_putx( a, 4 ); con_putc( ':' );
        for( i = 0; i < 8; i++ )
        {
            b[ i ] = *( uint8_t * ) a++;
            con_putc( ' ' ); con_putx( b[ i ], 2 );
        }
        con_puts( "  " );
        for( i = 0; i < 8; i++ ) con_putc( b[ i ] >= ' ' && b[ i ] < 0x7F ? b[ i ] : '.' );
        con_putc( '\n' );
    }
}

static void cmd_led( const char * arg )
{
    uint8_t n = number( &arg, 5 );

    if( n < 2 || n == 0xFF || *arg ) { con_puts( "led N (2-5): on <-> off\n" ); return; }
    SYS_LEDS ^= 1 << ( n - 2 );
    con_puts( SYS_LEDS & ( 1 << ( n - 2 ) ) ? "on\n" : "off\n" );
}

/* Write the running program's image to the SD card's boot partition (boot/boot.s).
 * The image in RAM never changes, so it is still as it was loaded. */
#define IMAGE       0x0200
#define IMAGE_END   ( *( uint16_t * ) ( IMAGE + 4 ) )
#define MBR_TABLE   0x1BE
#define BOOT_TYPE   0x7F

static uint8_t sector[ 512 ];

static const char * save( void )            /* returns what went wrong, or NULL */
{
    uint8_t n = ( uint8_t ) ( ( IMAGE_END - IMAGE + 511 ) >> 9 );
    uint8_t i, * p = sector + MBR_TABLE;
    uint32_t first;

    if( sd_init() ) return "no card";
    sd_lba = 0;
    if( sd_read( sector ) ) return "read error";
    if( sector[ 510 ] != 0x55 || sector[ 511 ] != 0xAA ) return "no partition table";
    for( i = 0; p[ 4 ] != BOOT_TYPE; p += 16 ) if( ++i == 4 ) return "no boot partition";
    first = *( uint32_t * ) ( p + 8 );
    if( first == 0 || *( uint32_t * ) ( p + 12 ) < n ) return "boot partition too small";

    sd_lba = first;
    for( i = 0; i < n; i++, sd_lba++ )
        if( sd_write( ( uint8_t * ) IMAGE + ( ( uint16_t ) i << 9 ) ) ) return "write error";
    sd_lba = first;
    for( p = ( uint8_t * ) IMAGE; p < ( uint8_t * ) IMAGE_END; p += 512, sd_lba++ )
    {
        /* Behind the image, in its last sector, are variables: they change. */
        uint16_t size = IMAGE_END - ( uint16_t ) p;

        if( size > 512 ) size = 512;
        if( sd_read( sector ) || memcmp( sector, p, size ) ) return "written, but reads back wrong";
    }
    return NULL;
}

static void cmd_save( const char * arg )
{
    const char * msg = save();
    ( void ) arg;

    if( !msg ) msg = "saved: starts at power-on";
    con_puts( msg );
    con_putc( '\n' );
}

static void cmd_echo( const char * arg )
{
    con_puts( arg );
    con_putc( '\n' );
}

static void cmd_clear( const char * arg )
{
    ( void ) arg;
    con_putc( '\f' );
}

static void cmd_reboot( const char * arg )
{
    ( void ) arg;
    board_reboot();
}

typedef struct
{
    const char * name;
    void ( * run )( const char * arg );
    const char * help;
} command_t;

static const command_t commands[] =
{
    { "help",   cmd_help,   "" },
    { "time",   cmd_time,   "show; set: HH:MM[:SS]" },
    { "uptime", cmd_uptime, "seconds since reset" },
    { "tasks",  cmd_tasks,  "every task" },
    { "top",    cmd_top,    "CPU time per task" },
    { "heap",   cmd_heap,   "FreeRTOS heap" },
    { "mem",    cmd_mem,    "64 bytes at HEXADDR" },
    { "led",    cmd_led,    "switch LED 2-5" },
    { "save",   cmd_save,   "this program to the SD card" },
    { "echo",   cmd_echo,   "print the rest" },
    { "clear",  cmd_clear,  "the screen" },
    { "reboot", cmd_reboot, "restart, or load (make run)" }
};
#define N_COMMANDS  ( sizeof( commands ) / sizeof( commands[ 0 ] ) )

static void cmd_help( const char * arg )
{
    uint8_t i;
    ( void ) arg;

    for( i = 1; i < N_COMMANDS; i++ )
    {
        con_pad( commands[ i ].name, 7 );
        con_puts( commands[ i ].help );
        con_putc( '\n' );
    }
}

/* ---- reading and running lines ----------------------------------------------------------- */

static void run( char * line )
{
    char * arg;
    uint8_t i;

    while( *line == ' ' ) line++;
    if( *line == 0 ) return;
    i = strlen( line );
    while( i && line[ i - 1 ] == ' ' ) line[ --i ] = 0;     /* spaces at the end */
    arg = strchr( line, ' ' );
    if( arg ) { *arg++ = 0; while( *arg == ' ' ) arg++; }
    else arg = line + i;

    for( i = 0; i < N_COMMANDS; i++ )
    {
        if( strcmp( line, commands[ i ].name ) == 0 )
        {
            commands[ i ].run( arg );
            return;
        }
    }
    con_puts( line ); con_puts( "? Try help\n" );
}

void vShellTask( void * pv )
{
    static char line[ LINE_MAX + 1 ];
    uint8_t len = 0;
    char c, last = 0;
    ( void ) pv;

    con_puts( "Type help\n> " );
    for( ;; )
    {
        c = con_getc();
        if( c == '\r' || ( c == '\n' && last != '\r' ) )    /* CR, LF or CR LF */
        {
            con_putc( '\n' );
            line[ len ] = 0;
            run( line );
            len = 0;
            con_puts( "> " );
        }
        else if( c == '\b' || c == 0x7F )
        {
            if( len ) { len--; con_puts( "\b \b" ); }
        }
        else if( c >= ' ' && c < 0x7F && len < LINE_MAX )
        {
            line[ len++ ] = c;
            con_putc( c );                                  /* echo */
        }
        last = c;
    }
}

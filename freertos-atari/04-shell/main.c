/* Lesson 04: a shell, a clock and background work, and a look inside the
 * kernel while it runs.
 *
 *   clock  priority 3  counts seconds, shown in the top right corner. It
 *                      sleeps in xTaskDelayUntil and needs the CPU for a
 *                      moment once a second: the highest priority keeps it
 *                      exact.
 *   shell  priority 2  reads keys and runs commands. It polls the keyboard
 *                      every tick (100 ms) and sleeps in between.
 *   bg     priority 1  searches for primes forever and never blocks. It gets
 *                      every cycle the other two leave, so the idle task
 *                      (priority 0) never runs.
 *
 * Commands: help, tasks, top, heap, uptime, bg, suspend NAME, resume NAME,
 * mem ADDR, sleep SECONDS, exit. */
#include <string.h>
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"

#define MAX_TASKS   6
#define LINE_MAX    ( CON_COLS - 2 )        /* after the "> " prompt */
#define VBI_HZ      50                      /* RTCLOK rate, PAL */

static volatile uint32_t ulSeconds;
static volatile uint32_t ulPrimes, ulLastPrime;

/* ------------------------------------------------------------------------ */

static void vClock( void * pv )
{
    TickType_t xLast = xTaskGetTickCount();
    char buf[ 12 ];
    ( void ) pv;

    for( ;; )
    {
        /* If the task was suspended, the missed wake-up times are already in
         * the past: it runs again at once until it has caught up. */
        xTaskDelayUntil( &xLast, pdMS_TO_TICKS( 1000 ) );
        ulSeconds++;
        fmt_u( buf, ulSeconds, 7 );
        strcat( buf, "s " );
        con_status( 40 - strlen( buf ), buf );
    }
}

static void vBackground( void * pv )
{
    uint32_t n, d;
    uint8_t prime;
    ( void ) pv;

    ulPrimes = 1;
    ulLastPrime = 2;

    for( n = 3; ; n += 2 )
    {
        prime = 1;
        for( d = 3; d * d <= n; d += 2 )
        {
            if( n % d == 0 ) { prime = 0; break; }
        }
        if( prime )
        {
            /* 32-bit stores take several instructions: keep readers from
             * seeing half of one. */
            taskENTER_CRITICAL();
            ulPrimes++;
            ulLastPrime = n;
            taskEXIT_CRITICAL();
        }
    }
}

/* ------------------------------------------------------------------------ */

static TaskStatus_t xStatus[ MAX_TASKS ];   /* static: too big for the shell's stack */

static const char * state_name( eTaskState s )
{
    switch( s )
    {
        case eRunning:   return "run";
        case eReady:     return "rdy";
        case eBlocked:   return "blk";
        case eSuspended: return "sus";
        default:         return "del";
    }
}

static void pad( const char * s, uint8_t width )
{
    uint8_t n = strlen( s );

    con_puts( s );
    while( n++ < width ) con_putc( ' ' );
}

static void cmd_tasks( void )
{
    UBaseType_t i, n = uxTaskGetSystemState( xStatus, MAX_TASKS, NULL );
    char buf[ 8 ];

    /* stk = fewest bytes of stack ever left free; tcb = the task control
     * block (the handle); ctx = its pxTopOfStack: where the port saved the
     * zero page, n and the hardware stack at its last switch. The running
     * task (the shell itself) has no saved context right now. */
    con_puts( "name     st  pr stk  tcb  ctx\n" );
    for( i = 0; i < n; i++ )
    {
        pad( xStatus[ i ].pcTaskName, 9 );
        con_puts( state_name( xStatus[ i ].eCurrentState ) );
        con_puts( fmt_u( buf, xStatus[ i ].uxCurrentPriority, 3 ) );
        con_puts( fmt_u( buf, xStatus[ i ].usStackHighWaterMark, 4 ) );
        con_puts( " " ); con_puts( fmt_x( buf, ( uint16_t ) xStatus[ i ].xHandle, 4 ) );
        con_puts( " " );
        con_puts( xStatus[ i ].eCurrentState == eRunning ? "----"
                  : fmt_x( buf, *( uint16_t * ) xStatus[ i ].xHandle, 4 ) );
        con_puts( "\n" );
    }
}

static void cmd_top( void )
{
    uint32_t total;
    UBaseType_t i, n = uxTaskGetSystemState( xStatus, MAX_TASKS, &total );
    char buf[ 12 ];

    con_puts( "name     cpu%   time\n" );
    for( i = 0; i < n; i++ )
    {
        pad( xStatus[ i ].pcTaskName, 9 );
        con_puts( fmt_u( buf, total ? xStatus[ i ].ulRunTimeCounter * 100 / total : 0, 4 ) );
        con_puts( fmt_u( buf, xStatus[ i ].ulRunTimeCounter / VBI_HZ, 6 ) );
        con_puts( "s\n" );
    }
}

static void cmd_heap( void )
{
    con_puts( "heap size " ); con_putu( configTOTAL_HEAP_SIZE );
    con_puts( "\nfree      " ); con_putu( xPortGetFreeHeapSize() );
    con_puts( "\nmin free  " ); con_putu( xPortGetMinimumEverFreeHeapSize() );
    con_puts( "\n" );
}

static void cmd_uptime( void )
{
    con_puts( "up " ); con_putu( ulSeconds );
    con_puts( " s, tick " ); con_putu( xTaskGetTickCount() );
    con_puts( " (" ); con_putu( configTICK_RATE_HZ ); con_puts( " Hz)\n" );
}

static void cmd_bg( void )
{
    uint32_t n, last;

    taskENTER_CRITICAL();
    n = ulPrimes;
    last = ulLastPrime;
    taskEXIT_CRITICAL();
    con_puts( "primes found " ); con_putu( n );
    con_puts( ", last " ); con_putu( last ); con_puts( "\n" );
}

static void cmd_suspend( const char * name, uint8_t suspend )
{
    TaskHandle_t h;

    if( strcmp( name, "shell" ) == 0 || strcmp( name, "IDLE" ) == 0 )
    {
        con_puts( "not that one\n" );
        return;
    }
    h = xTaskGetHandle( name );
    if( h == NULL )
    {
        con_puts( "no task " ); con_puts( name ); con_puts( "\n" );
        return;
    }
    if( suspend ) vTaskSuspend( h );
    else vTaskResume( h );
}

static uint16_t parse_hex( const char * s )
{
    uint16_t v = 0;
    char c;

    while( ( c = *s++ ) != 0 )
    {
        if( c >= '0' && c <= '9' )      v = ( v << 4 ) | ( c - '0' );
        else if( c >= 'a' && c <= 'f' ) v = ( v << 4 ) | ( c - 'a' + 10 );
        else if( c >= 'A' && c <= 'F' ) v = ( v << 4 ) | ( c - 'A' + 10 );
        else break;
    }
    return v;
}

static uint16_t parse_dec( const char * s )
{
    uint16_t v = 0;

    while( *s >= '0' && *s <= '9' ) v = v * 10 + ( *s++ - '0' );
    return v;
}

static void cmd_mem( const char * arg )
{
    uint8_t * p = ( uint8_t * ) parse_hex( arg );
    uint8_t r, i;
    char buf[ 6 ];

    for( r = 0; r < 8; r++ )
    {
        con_puts( fmt_x( buf, ( uint16_t ) p, 4 ) ); con_puts( ":" );
        for( i = 0; i < 8; i++ )
        {
            con_puts( " " ); con_puts( fmt_x( buf, *p++, 2 ) );
        }
        con_puts( "\n" );
    }
}

static void run( char * line )
{
    char * arg = strchr( line, ' ' );
    char * c;

    if( arg ) *arg++ = 0;
    else arg = line + strlen( line );
    for( c = line; *c; c++ ) if( *c >= 'A' && *c <= 'Z' ) *c += 'a' - 'A';

    if( *line == 0 ) return;
    else if( strcmp( line, "help" ) == 0 )
        con_puts( "tasks top heap uptime bg\nsuspend NAME  resume NAME\nmem HEXADDR  sleep SECONDS  exit\n" );
    else if( strcmp( line, "tasks" ) == 0 )   cmd_tasks();
    else if( strcmp( line, "top" ) == 0 )     cmd_top();
    else if( strcmp( line, "heap" ) == 0 )    cmd_heap();
    else if( strcmp( line, "uptime" ) == 0 )  cmd_uptime();
    else if( strcmp( line, "bg" ) == 0 )      cmd_bg();
    else if( strcmp( line, "suspend" ) == 0 ) cmd_suspend( arg, 1 );
    else if( strcmp( line, "resume" ) == 0 )  cmd_suspend( arg, 0 );
    else if( strcmp( line, "mem" ) == 0 )     cmd_mem( arg );
    else if( strcmp( line, "sleep" ) == 0 )   vTaskDelay( ( TickType_t ) parse_dec( arg ) * configTICK_RATE_HZ );
    else if( strcmp( line, "exit" ) == 0 )    lesson_done( ulSeconds >= 3 && ulPrimes > 1 );
    else { con_puts( "unknown: " ); con_puts( line ); con_puts( " (try help)\n" ); }
}

static void vShell( void * pv )
{
    char line[ LINE_MAX + 1 ];
    uint8_t len = 0;
    int c;
    ( void ) pv;

    con_puts( "Type help and press Return.\n> " );

    for( ;; )
    {
        c = con_getc();
        if( c < 0 )
        {
            vTaskDelay( 1 );                    /* nothing typed: sleep one tick */
        }
        else if( c == '\n' )
        {
            con_puts( "\n" );
            line[ len ] = 0;
            run( line );
            len = 0;
            con_puts( "> " );
        }
        else if( c == CON_BS )
        {
            if( len > 0 ) { len--; con_backspace(); }
        }
        else if( c >= ' ' && c < 0x7B && len < LINE_MAX )
        {
            line[ len++ ] = ( char ) c;
            con_putc( ( char ) c );            /* echo */
        }
    }
}

/* ------------------------------------------------------------------------ */

int main( void )
{
    board_init();
    con_status( CON_LEFT, "FreeRTOS " tskKERNEL_VERSION_NUMBER " shell" );
    con_puts( "FreeRTOS on 6502 (Atari 800): 04-shell\n" );

    xTaskCreate( vClock, "clock", configMINIMAL_STACK_SIZE, NULL, 3, NULL );
    xTaskCreate( vShell, "shell", configMINIMAL_STACK_SIZE * 2, NULL, 2, NULL );
    xTaskCreate( vBackground, "bg", configMINIMAL_STACK_SIZE, NULL, 1, NULL );
    vTaskStartScheduler();

    con_puts( "Scheduler failed to start\n" );
    lesson_done( 0 );
    return 0;
}

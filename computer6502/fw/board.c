#include <string.h>
#include "FreeRTOS.h"
#include "task.h"
#include "semphr.h"
#include "hw.h"
#include "shared.h"
#include "board.h"

static SemaphoreHandle_t con_mutex;

void board_init( void )
{
    UART_LCR = LCR_DLAB | LCR_8N1;
    UART_DLL = UART_DIVISOR;
    UART_DLM = 0;
    UART_LCR = LCR_8N1;
    INT_ENABLE( 0 ) = INT_UART | INT_TIMER;
    con_mutex = xSemaphoreCreateMutex();
    SYS_CORES = CORES_BOTH;                 /* RAM is ready: core 1 may start */
}

void board_reboot( void )
{
    while( !( UART_LSR & LSR_TEMT ) ) { }   /* let the last character out */
    SYS_RESET = RESET_KEY;
    for( ;; ) { }
}

/* ---- output -------------------------------------------------------------------- */

static void uart_tx( char c )
{
    while( !( UART_LSR & LSR_THRE ) ) { }
    UART_DATA = c;
}

/* One character to both consoles. Waits while the UART or the ring is full. */
static void raw_putc( char c )
{
    if( c == '\n' ) uart_tx( '\r' );
    if( c == '\f' )
    {
        uart_tx( 0x1B ); uart_tx( '[' ); uart_tx( '2' ); uart_tx( 'J' );    /* clear */
        uart_tx( 0x1B ); uart_tx( '[' ); uart_tx( 'H' );                    /* home */
    }
    else uart_tx( c );

    while( ( uint8_t ) ( scr_head + 1 ) == scr_tail ) { }
    scr_ring[ scr_head ] = c;
    scr_head++;
}

static void raw_puts( const char * s )
{
    while( *s ) raw_putc( *s++ );
}

void con_puts( const char * s )
{
    uint8_t locked = xTaskGetSchedulerState() == taskSCHEDULER_RUNNING;

    if( locked ) xSemaphoreTake( con_mutex, portMAX_DELAY );
    raw_puts( s );
    if( locked ) xSemaphoreGive( con_mutex );
}

void con_putc( char c )
{
    char s[ 2 ];

    s[ 0 ] = c;
    s[ 1 ] = 0;
    con_puts( s );
}

void con_putur( uint32_t v, uint8_t width )
{
    char buf[ 12 ];
    uint8_t i = 11;

    buf[ 11 ] = 0;
    do { buf[ --i ] = '0' + ( uint8_t ) ( v % 10 ); v /= 10; } while( v );
    while( i && 11 - i < width ) buf[ --i ] = ' ';
    con_puts( buf + i );
}

void con_putu( uint32_t v )
{
    con_putur( v, 0 );
}

void con_put2( uint8_t v )
{
    char s[ 3 ];

    s[ 0 ] = '0' + v / 10;
    s[ 1 ] = '0' + v % 10;
    s[ 2 ] = 0;
    con_puts( s );
}

void con_putx( uint16_t v, uint8_t digits )
{
    char s[ 5 ];

    s[ digits ] = 0;
    while( digits )
    {
        s[ --digits ] = "0123456789abcdef"[ v & 15 ];
        v >>= 4;
    }
    con_puts( s );
}

void con_pad( const char * s, uint8_t width )
{
    uint8_t n = strlen( s );

    con_puts( s );
    while( n++ < width ) con_putc( ' ' );
}

/* ---- input: UART interrupt -> ring -> con_getc ------------------------------------ */

static volatile uint8_t rx_ring[ 256 ];
static volatile uint8_t rx_head, rx_tail;
static TaskHandle_t rx_reader;

void con_set_reader( TaskHandle_t t )
{
    rx_reader = t;
}

char con_getc( void )
{
    char c;

    while( rx_tail == rx_head ) ulTaskNotifyTake( pdTRUE, portMAX_DELAY );
    c = rx_ring[ rx_tail ];
    rx_tail++;
    return c;
}

/* Called by the port's interrupt entry (portasm.s) with the running task's
 * context saved. Returns nonzero if another task should run now. */
uint8_t ucBoardISR( void )
{
    static BaseType_t woken;
    static uint8_t got, c;

    woken = pdFALSE;

    if( UART_LSR & LSR_DR )
    {
        got = 0;
        do
        {
            c = UART_DATA;
            if( ( uint8_t ) ( rx_head + 1 ) != rx_tail )    /* full: drop it */
            {
                rx_ring[ rx_head ] = c;
                rx_head++;
                got = 1;
            }
        } while( UART_LSR & LSR_DR );
        if( got && rx_reader ) vTaskNotifyGiveFromISR( rx_reader, &woken );
    }

    if( TIM_CTRL & TIM_PENDING )
    {
        TIM_ACK = 0;
        if( xTaskIncrementTick() != pdFALSE ) woken = pdTRUE;
    }
    return woken;
}

/* ---- time ------------------------------------------------------------------------- */

void board_show_time( uint8_t h, uint8_t m, uint8_t s )
{
    taskENTER_CRITICAL();
    clk_h = h;  clk_m = m;  clk_s = s;
    clk_seq++;                              /* last: core 1 draws it now */
    taskEXIT_CRITICAL();
}

uint32_t board_time_100us( void )
{
    static uint8_t t[ 4 ];                  /* only used with interrupts masked */
    uint32_t v;

    taskENTER_CRITICAL();                   /* reading byte 0 latches the others */
    t[ 0 ] = TIM_COUNT( 0 );
    t[ 1 ] = TIM_COUNT( 1 );
    t[ 2 ] = TIM_COUNT( 2 );
    t[ 3 ] = TIM_COUNT( 3 );
    v = *( uint32_t * ) t;
    taskEXIT_CRITICAL();
    return v;
}

/* ---- when something is badly wrong: say so on both consoles and stop ----------------- */

static void die( const char * what, const char * who )
{
    taskDISABLE_INTERRUPTS();
    raw_puts( "\n*** " ); raw_puts( what ); raw_puts( who ); raw_puts( " ***\n" );
    for( ;; ) { }
}

void vAssertCalled( const char * file, int line )
{
    char s[ 6 ];
    uint8_t i = 5;

    s[ 5 ] = 0;
    do { s[ --i ] = '0' + ( uint8_t ) ( line % 10 ); line /= 10; } while( line && i );
    raw_puts( "\nline " ); raw_puts( s + i );
    die( "assert in ", file );
}

void vBoardBRK( void )
{
    die( "BRK: the program ran into the weeds", "" );
}

void vApplicationMallocFailedHook( void )
{
    die( "out of heap", "" );
}

void vApplicationStackOverflowHook( TaskHandle_t t, char * name )
{
    ( void ) t;
    die( "stack overflow: ", name );
}

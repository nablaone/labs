#include <string.h>
#include "FreeRTOS.h"
#include "task.h"
#include "semphr.h"
#include "hw.h"
#include "shared.h"
#include "board.h"

static SemaphoreHandle_t con_mutex;
static TaskHandle_t display;
static volatile uint8_t panic;              /* die() was called: the other core stops */

/* boot/boot.s: ends with a 0; it begins with \r */
#define BOOT_LOG    ( ( const char * ) 0x0100 )

void board_init( void )
{
    const char * log;

    UART_LCR = LCR_DLAB | LCR_8N1;
    UART_DLL = UART_DIVISOR;
    UART_DLM = 0;
    UART_LCR = LCR_8N1;
    con_mutex = xSemaphoreCreateMutex();
    /* The boot ROM's text is on the screen already: the display goes on below it. This is
     * in core 0's own memory, so take it now, before tasks run on both cores. */
    if( *BOOT_LOG == '\r' )
        for( log = BOOT_LOG; *log; log++ )
            if( *log != '\r' ) scr_ring[ scr_head++ ] = *log;
    xTaskCreate( vDisplayTask, "display", configMINIMAL_STACK_SIZE * 2, NULL, 1, &display );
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

/* There is something to draw: wake the display task if it sleeps. (It announces
 * that it will sleep, and then looks once more. So either it sees the news, or we
 * see scr_sleeps.) */
static void wake_display( void )
{
    if( scr_sleeps )
    {
        scr_sleeps = 0;
        xTaskNotifyGive( display );
    }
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

    while( ( uint8_t ) ( scr_head + 1 ) == scr_tail )
    {
        if( panic ) display_flush();        /* the display task has stopped */
        else { wake_display(); vTaskDelay( 1 ); }
    }
    scr_ring[ scr_head ] = c;
    scr_head++;
}

static void raw_puts( const char * s )
{
    while( *s ) raw_putc( *s++ );
}

void con_puts( const char * s )
{
    xSemaphoreTake( con_mutex, portMAX_DELAY );     /* (before the scheduler: always free) */
    raw_puts( s );
    wake_display();
    xSemaphoreGive( con_mutex );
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
static volatile uint8_t rx_sleeps;          /* the reader sleeps, or is about to */

void con_set_reader( TaskHandle_t t )
{
    rx_reader = t;
}

char con_getc( void )
{
    char c;

    while( rx_tail == rx_head )
    {
        rx_sleeps = 1;                      /* first say so, then look once more */
        if( rx_tail == rx_head ) ulTaskNotifyTake( pdTRUE, portMAX_DELAY );
        rx_sleeps = 0;
    }
    c = rx_ring[ rx_tail ];
    rx_tail++;
    return c;
}

/* From the UART's FIFO into the ring. The FIFO holds 64 characters, 5.7 ms at full
 * speed. A tick with a task switch keeps interrupts masked for about 2 ms; to keep a
 * margin, the interrupt code calls this between its steps, too. Core 0 only. */
static void rx_poll( void )
{
    static uint8_t c;

    while( UART_LSR & LSR_DR )
    {
        c = UART_DATA;
        if( ( uint8_t ) ( rx_head + 1 ) != rx_tail )        /* full: drop it */
        {
            rx_ring[ rx_head ] = c;
            rx_head++;
        }
    }
}

/* Called by the port's interrupt entry (portasm.s) with the running task's
 * context saved, on either core. Returns nonzero if another task should run now. */
uint8_t ucBoardISR( void )
{
    static BaseType_t woken;                /* static: only core 0 gets that far */
    static uint8_t mask;
    uint8_t core = smp_core();
    uint8_t why = INT_ACTIVE( core );

    if( panic ) for( ;; ) vPortWait();      /* interrupts are masked here */
    if( why & INT_BELL ) INT_ANSWER = core + 1;     /* the other core wants us to switch */
    if( core ) return 1;

    woken = ( why & INT_BELL ) != 0;
    rx_poll();
    if( rx_sleeps && rx_head != rx_tail )   /* a notification for each character is slow */
    {
        rx_sleeps = 0;
        vTaskNotifyGiveFromISR( rx_reader, &woken );
    }
    if( why & INT_TIMER )
    {
        TIM_ACK = 0;
        mask = taskENTER_CRITICAL_FROM_ISR();
        if( xTaskIncrementTick() != pdFALSE ) woken = pdTRUE;
        taskEXIT_CRITICAL_FROM_ISR( mask );
        rx_poll();
    }
    return woken;
}

/* Called in the middle of every task switch (FreeRTOSConfig.h) and after it, with
 * interrupts masked. */
void vBoardSwitch( void )
{
    if( smp_core() ) return;
    rx_poll();
    if( rx_sleeps && rx_head != rx_tail ) INT_RING = 1;     /* ucBoardISR wakes the reader */
}

/* ---- time ------------------------------------------------------------------------- */

void board_show_time( uint8_t h, uint8_t m, uint8_t s )
{
    taskENTER_CRITICAL();
    clk_h = h;  clk_m = m;  clk_s = s;
    clk_seq++;
    taskEXIT_CRITICAL();
    wake_display();
}

/* ---- when something is badly wrong: say so on both consoles and stop ----------------- */

/* The other core stops in ucBoardISR. If it has interrupts masked, it is waiting for
 * a lock that this core will never give back, or it stops as soon as it is done. */
static void stop_everything( void )
{
    uint32_t t;

    taskDISABLE_INTERRUPTS();
    if( panic ) return;
    panic = 1;
    INT_RING = 3;
    t = board_time_100us();
    while( board_time_100us() - t < 50 ) { }
}

static void die( const char * what, const char * who )
{
    stop_everything();
    raw_puts( "\n*** " ); raw_puts( what ); raw_puts( who ); raw_puts( " ***\n" );
    display_flush();
    for( ;; ) { }
}

void vAssertCalled( const char * file, int line )
{
    char s[ 6 ];
    uint8_t i = 5;

    stop_everything();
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

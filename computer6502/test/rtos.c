/* FreeRTOS on two cores: does it keep its promises? A program image of its own,
 * with the same kernel, port and board support as the firmware:
 *
 *     make rtostest     on the board: runs it again and again
 *     make sim          in simulation: once
 *
 * The task "test" starts workers and checks what they did. */
#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "semphr.h"
#include "board.h"

#define WORKERS     5           /* an odd number: they must take turns on both cores */
#define STACK       ( configMINIMAL_STACK_SIZE * 2 )
#define TIMEOUT     pdMS_TO_TICKS( 5000 )

static TaskHandle_t tester;
static uint8_t failures;
static uint32_t took;                       /* run(): until the last one finished, 100 us */
static volatile uint8_t bad, meet[ 2 ], inside;
static volatile uint16_t counter;
static volatile uint16_t moves[ WORKERS ], on_core[ 2 ];
static SemaphoreHandle_t mutex;
static QueueHandle_t queue;

static void check( uint8_t ok, const char * name )
{
    con_puts( ok ? "ok   " : "FAIL " );
    con_puts( name );
    con_puts( "\n" );
    if( !ok ) failures++;
}

static void finished( void )                /* the end of every worker */
{
    xTaskNotifyGive( tester );
    vTaskDelete( NULL );
}

/* Start n workers with numbers 0..n-1 and wait until all are finished. */
static uint8_t run( TaskFunction_t f, uint8_t n, UBaseType_t prio )
{
    uint8_t i;
    size_t heap = xPortGetFreeHeapSize();

    bad = 0;
    took = board_time_100us();
    for( i = 0; i < n; i++ )
        if( xTaskCreate( f, "worker", STACK, ( void * ) i, prio, NULL ) != pdPASS ) return 0;
    while( n-- )
        if( ulTaskNotifyTake( pdFALSE, TIMEOUT ) == 0 )
        {
            con_puts( "FAIL a worker hangs\n" );
            con_puts( "FAIL: stopped\n" );
            vTaskSuspendAll();
            for( ;; ) { }
        }
    took = board_time_100us() - took;
    for( i = 0; xPortGetFreeHeapSize() != heap; i++ )       /* the idle task frees them */
    {
        if( i == 50 ) { con_puts( "FAIL deleted tasks are not freed\n" ); return 0; }
        vTaskDelay( 1 );
    }
    return !bad;
}

/* ---- both cores at once ---------------------------------------------------------- */

/* Two tasks answer each other without ever blocking. On one core each answer would
 * take a time slice, 10 ms. */
static void meeting( void * pv )
{
    uint8_t me = ( uint8_t ) pv;
    uint8_t i;

    for( i = 1; i != 201; i++ )
    {
        meet[ me ] = i;
        while( meet[ me ^ 1 ] != i && meet[ me ^ 1 ] != ( uint8_t ) ( i + 1 ) ) { }
    }
    finished();
}

/* ---- is a task's state safe? ----------------------------------------------------------- */

/* Uses everything that must survive a task switch and a move to the other core:
 * the C stack, the hardware stack (recursion), the runtime's zero page (long
 * arithmetic) and jmpvec (function pointers). */
static uint32_t deep( uint32_t x, uint8_t n );
static uint32_t f0( uint32_t x, uint8_t n ) { return deep( x * 1103515245UL + 12345, n ); }
static uint32_t f1( uint32_t x, uint8_t n ) { return deep( x / 7 + ( x % 13 << 20 ), n ); }
static uint32_t f2( uint32_t x, uint8_t n ) { return deep( ( x >> 3 ) ^ ( x << 5 ), n ); }
static uint32_t ( * const step[] )( uint32_t x, uint8_t n ) = { f0, f1, f2, f1 };

static uint32_t deep( uint32_t x, uint8_t n )
{
    uint32_t y;

    if( n == 0 ) return x;
    y = step[ ( uint8_t ) x & 3 ]( x, n - 1 );
    return y + n;
}

static uint32_t expect[ WORKERS ];

static void compute( void * pv )
{
    uint8_t me = ( uint8_t ) pv;
    uint8_t core, last = smp_core();
    TickType_t end = xTaskGetTickCount() + pdMS_TO_TICKS( 700 );

    do
    {
        if( deep( 1000 + me, 6 ) != expect[ me ] ) bad = 1;
        core = smp_core();
        if( core != last ) { moves[ me ]++; last = core; }
        on_core[ core ]++;                  /* only for information: not exact */
    } while( ( TickType_t ) ( end - xTaskGetTickCount() ) < 0x8000U );
    finished();
}

/* Almost only calls through function pointers, a different function in every task:
 * a tick often lands just before the jump. (With an argument: without one, cc65 calls
 * in another way.) */
static uint8_t n0( uint8_t x ) { return x + 0; }
static uint8_t n1( uint8_t x ) { return x + 1; }
static uint8_t n2( uint8_t x ) { return x + 2; }
static uint8_t n3( uint8_t x ) { return x + 3; }
static uint8_t n4( uint8_t x ) { return x + 4; }
static uint8_t ( * const number[ WORKERS ] )( uint8_t x ) = { n0, n1, n2, n3, n4 };

static void caller( void * pv )
{
    uint8_t me = ( uint8_t ) pv;
    uint8_t ( * f )( uint8_t x ) = number[ me ];
    uint8_t i;
    TickType_t end = xTaskGetTickCount() + pdMS_TO_TICKS( 500 );

    do
    {
        for( i = 0; i < 100; i++ ) if( f( 10 ) != 10 + me ) bad = 1;
    } while( ( TickType_t ) ( end - xTaskGetTickCount() ) < 0x8000U );
    finished();
}

/* A fixed amount of work, to compare times */
static void work( void * pv )
{
    uint8_t i;

    for( i = 0; i < 60; i++ ) if( deep( 1000 + ( uint8_t ) pv, 6 ) != expect[ ( uint8_t ) pv ] ) bad = 1;
    finished();
}

/* ---- keeping others out ------------------------------------------------------------------ */

static void add( void )                     /* loses counts if two do it at once */
{
    if( ++inside != 1 ) bad = 1;
    counter++;
    inside--;
}

static void critical( void * pv )
{
    uint16_t i;
    ( void ) pv;

    for( i = 0; i < 250; i++ )
    {
        taskENTER_CRITICAL();
        taskENTER_CRITICAL();
        add();
        taskEXIT_CRITICAL();
        add();
        taskEXIT_CRITICAL();
    }
    finished();
}

static void suspender( void * pv )
{
    uint8_t i;
    ( void ) pv;

    for( i = 0; i < 100; i++ )
    {
        vTaskSuspendAll();
        add();
        xTaskResumeAll();
    }
    finished();
}

static void locker( void * pv )
{
    uint8_t i;

    for( i = 0; i < 100; i++ )
    {
        if( xSemaphoreTake( mutex, TIMEOUT ) != pdTRUE ) { bad = 1; break; }
        add();
        if( ( i & 15 ) == ( uint8_t ) pv ) vTaskDelay( 1 );     /* sleep with it: others must wait */
        xSemaphoreGive( mutex );
    }
    finished();
}

/* ---- messages ------------------------------------------------------------------------------ */

static void messages( void * pv )           /* 0 and 1 send, 2 receives */
{
    uint16_t i, m;
    static uint16_t next[ 2 ];

    if( ( uint8_t ) pv < 2 )
    {
        for( i = 0; i < 200; i++ )
        {
            m = i | ( ( uint16_t ) pv << 15 );
            if( xQueueSend( queue, &m, TIMEOUT ) != pdTRUE ) bad = 1;
        }
    }
    else
    {
        next[ 0 ] = next[ 1 ] = 0;
        for( i = 0; i < 400; i++ )
        {
            if( xQueueReceive( queue, &m, TIMEOUT ) != pdTRUE ) { bad = 1; break; }
            if( ( m & 0x7FFF ) != next[ m >> 15 ] ) bad = 1;    /* each sender's in order */
            next[ m >> 15 ]++;
        }
    }
    finished();
}

static TaskHandle_t player[ 2 ];

static void pingpong( void * pv )
{
    uint8_t me = ( uint8_t ) pv;
    uint8_t i;

    player[ me ] = xTaskGetCurrentTaskHandle();
    while( !player[ me ^ 1 ] ) vTaskDelay( 1 );
    if( me == 0 ) xTaskNotifyGive( player[ 1 ] );
    for( i = 0; i < 200; i++ )
    {
        if( ulTaskNotifyTake( pdFALSE, TIMEOUT ) != 1 ) { bad = 1; break; }
        counter++;
        if( me == 1 || i < 199 ) xTaskNotifyGive( player[ me ^ 1 ] );
    }
    /* (nobody waits for the last one: the partner may be gone) */
    finished();
}

/* ---- priorities ---------------------------------------------------------------------------------- */

static volatile uint8_t stop;

static void hog( void * pv )                /* never blocks */
{
    ( void ) pv;
    while( !stop ) { }
    finished();
}

/* Two wake up at the same tick, so on both cores, and one of them ends later. */
static void pair( void * pv )
{
    volatile uint8_t i;

    vTaskDelay( 2 );
    if( pv ) for( i = 0; i < 250; i++ ) { }
    vTaskDelete( NULL );
}

static void nothing( void * pv )
{
    ( void ) pv;
    finished();
}

/* ---- the tests ------------------------------------------------------------------------------------ */

static void test_all( void )
{
    uint8_t i, ok;
    uint16_t t, one, two;
    uint32_t t0;
    TickType_t from;
    size_t heap;

    for( i = 0; i < WORKERS; i++ ) { expect[ i ] = deep( 1000 + i, 6 ); moves[ i ] = 0; }
    on_core[ 0 ] = on_core[ 1 ] = 0;

    meet[ 0 ] = meet[ 1 ] = 0;
    ok = run( meeting, 2, 2 );
    check( ok && took < 2000, "two tasks run at the same time" );

    ok = run( compute, WORKERS, 2 );
    check( ok, "tasks keep their state when they switch and move" );
    con_puts( "     moves " );
    for( t = i = 0; i < WORKERS; i++ ) { t += moves[ i ]; con_putu( moves[ i ] ); con_putc( ' ' ); }
    con_puts( ", rounds on core 0 " ); con_putu( on_core[ 0 ] );
    con_puts( ", 1 " ); con_putu( on_core[ 1 ] ); con_putc( '\n' );
    check( t > 0 && on_core[ 0 ] && on_core[ 1 ], "tasks move between the cores" );

    check( run( caller, WORKERS, 2 ), "every task calls its own function" );

    ok = run( work, 1, 2 );
    one = took;
    ok &= run( work, 2, 2 );
    two = took;
    check( ok && two < one + one / 2 + one / 4, "two cores do more than one" );
    con_puts( "     speed-up " );
    t = 200UL * one / two;
    con_putu( t / 100 ); con_putc( '.' ); con_put2( t % 100 ); con_putc( '\n' );

    counter = inside = 0;
    check( run( critical, WORKERS, 2 ) && counter == 2500, "critical sections" );
    counter = 0;
    check( run( suspender, WORKERS, 2 ) && counter == 500, "scheduler suspended" );
    counter = 0;
    check( run( locker, WORKERS, 2 ) && counter == 500, "a mutex" );

    check( run( messages, 3, 2 ), "a queue: two senders, one receiver" );

    counter = 0;
    player[ 0 ] = player[ 1 ] = NULL;
    ok = run( pingpong, 2, 2 );
    t = took;
    check( ok, "200 notifications there and back" );
    con_puts( "     " ); con_putu( t / 2 ); con_puts( " us each round\n" );

    /* This task has a higher priority than the hogs on both cores. */
    stop = 0;
    for( i = 0; i < 3; i++ ) xTaskCreate( hog, "hog", STACK, NULL, 1, NULL );
    from = xTaskGetTickCount();
    t0 = board_time_100us();
    for( i = 0; i < 20; i++ ) xTaskDelayUntil( &from, 2 );
    t = board_time_100us() - t0;
    ok = t >= 3890 && t <= 4020;
    stop = 1;
    for( i = 0; i < 3; i++ ) ok &= ulTaskNotifyTake( pdFALSE, TIMEOUT ) != 0;
    vTaskDelay( 20 );                       /* the idle task frees them */
    check( ok, "delays are exact while both cores are busy" );

    heap = xPortGetFreeHeapSize();
    for( ok = 1, i = 0; i < 20; i++ ) ok &= run( nothing, 2, i & 1 ? 1 : 3 );
    check( ok, "40 tasks created and deleted" );

    for( ok = 1, i = 0; i < 8; i++ )
    {
        xTaskCreate( pair, "pair", STACK, ( void * ) ( i & 1 ), 2, NULL );
        xTaskCreate( pair, "pair", STACK, ( void * ) ( ~i & 1 ), 2, NULL );
        if( i & 2 ) xTaskCreate( pair, "pair", STACK, NULL, 1, NULL );
        vTaskDelay( 15 );                   /* everybody sleeps: does the right idle task wake up? */
        if( xPortGetFreeHeapSize() != heap ) ok = 0;
    }
    check( ok && xPortGetFreeHeapSize() == heap, "their memory is freed while all sleep" );
}

static void test( void * pv )
{
    uint16_t pass = 0;
    ( void ) pv;

    for( ;; )
    {
        con_puts( "\nFreeRTOS test, pass " ); con_putu( ++pass ); con_puts( "\n" );
        failures = 0;
        test_all();
        if( failures ) { con_puts( "FAIL: " ); con_putu( failures ); con_puts( " tests\n" ); }
        else con_puts( "PASS\n" );
    }
}

static void key( void * pv )                /* any character: back to the boot ROM */
{
    ( void ) pv;
    con_getc();
    board_reboot();
}

int main( void )
{
    TaskHandle_t k;

    board_init();
    mutex = xSemaphoreCreateMutex();
    queue = xQueueCreate( 5, sizeof( uint16_t ) );
    xTaskCreate( key, "key", configMINIMAL_STACK_SIZE, NULL, 3, &k );
    con_set_reader( k );
    xTaskCreate( test, "test", STACK, NULL, 3, &tester );
    vTaskStartScheduler();
    return 0;
}

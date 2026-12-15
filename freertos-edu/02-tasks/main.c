/* Lesson 02: priorities, preemption and time slicing.
 *
 * Two "busy" tasks at priority 1 never block: they only count. With equal
 * priority, the tick interrupt switches between them every tick (time
 * slicing), so both counters grow.
 *
 * The monitor task at priority 2 sleeps for 100 ms at a time. When its delay
 * ends, the tick interrupt makes it ready, and because it has a higher
 * priority it preempts whichever busy task is running, at once.
 *
 * The idle task (priority 0) never runs here: some higher-priority task is
 * always ready. That is "starvation", and why real tasks should block. */
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"

static volatile uint32_t ulCountA, ulCountB;

static void vBusy( void * pv )
{
    volatile uint32_t * pulCount = pv;

    for( ;; )
    {
        ( *pulCount )++;                        /* no blocking call: always ready */
    }
}

static void vMonitor( void * pv )
{
    ( void ) pv;

    for( int i = 1; i <= 5; i++ )
    {
        vTaskDelay( pdMS_TO_TICKS( 100 ) );     /* the busy tasks share this time */
        uint32_t a = ulCountA, b = ulCountB;
        uart_puts( "[tick " ); uart_putu( xTaskGetTickCount() );
        uart_puts( "] A=" ); uart_putu( a ); uart_puts( " B=" ); uart_putu( b ); uart_puts( "\n" );
    }

    /* Both made progress, and neither got everything. */
    uint32_t a = ulCountA, b = ulCountB;
    lesson_done( a > b / 4 && b > a / 4 );
}

int main( void )
{
    uart_puts( "FreeRTOS " tskKERNEL_VERSION_NUMBER " on RV32 (QEMU virt): 02-tasks\n" );

    xTaskCreate( vBusy, "busyA", configMINIMAL_STACK_SIZE, ( void * ) &ulCountA, 1, NULL );
    xTaskCreate( vBusy, "busyB", configMINIMAL_STACK_SIZE, ( void * ) &ulCountB, 1, NULL );
    xTaskCreate( vMonitor, "monitor", configMINIMAL_STACK_SIZE, NULL, 2, NULL );
    vTaskStartScheduler();

    uart_puts( "Scheduler failed to start\n" );
    qemu_exit( 1 );
}

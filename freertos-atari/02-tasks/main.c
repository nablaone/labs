/* Lesson 02: preemption and time slicing on a 6502.
 *
 * Two busy tasks at priority 1 never block. Every tick (100 ms) the timer IRQ
 * interrupts one of them mid-instruction stream, saves everything it was
 * using (registers, hardware stack, cc65 zero page) and resumes the other:
 * both counters grow, as if each had the CPU to itself.
 *
 * The monitor at priority 2 sleeps for 1 s; when it wakes, it preempts
 * whichever busy task is running. The idle task never runs: something with a
 * higher priority is always ready. */
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"

static volatile uint32_t ulCountA, ulCountB;

static void vBusy( void * pv )
{
    volatile uint32_t * pulCount = pv;

    for( ;; )
    {
        ( *pulCount )++;
    }
}

static void vMonitor( void * pv )
{
    uint8_t i;
    uint32_t a, b;
    ( void ) pv;

    for( i = 1; i <= 3; i++ )
    {
        vTaskDelay( pdMS_TO_TICKS( 1000 ) );
        a = ulCountA; b = ulCountB;
        con_puts( "[tick " ); con_putu( xTaskGetTickCount() );
        con_puts( "] A=" ); con_putu( a ); con_puts( " B=" ); con_putu( b ); con_puts( "\n" );
    }

    /* Both made progress, and neither got everything. */
    a = ulCountA; b = ulCountB;
    lesson_done( a > b / 4 && b > a / 4 );
}

int main( void )
{
    board_init();
    con_puts( "FreeRTOS " tskKERNEL_VERSION_NUMBER " on 6502 (Atari 800): 02-tasks\n" );

    xTaskCreate( vBusy, "busyA", configMINIMAL_STACK_SIZE, ( void * ) &ulCountA, 1, NULL );
    xTaskCreate( vBusy, "busyB", configMINIMAL_STACK_SIZE, ( void * ) &ulCountB, 1, NULL );
    xTaskCreate( vMonitor, "monitor", configMINIMAL_STACK_SIZE, NULL, 2, NULL );
    vTaskStartScheduler();

    con_puts( "Scheduler failed to start\n" );
    lesson_done( 0 );
    return 0;
}

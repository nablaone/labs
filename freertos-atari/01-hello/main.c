/* Lesson 01: one task on a 6502.
 *
 * main() runs on cc65's own C stack. vTaskStartScheduler() creates the idle
 * task, starts the POKEY timer (the 10 Hz tick) and jumps into the first task
 * through restore in port/portasm.s; it never returns.
 *
 * vTaskDelay() blocks the task: the switch copies its hardware stack and
 * cc65's zero page onto its own stack and runs the idle task until the tick
 * count reaches the wake-up time. */
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"

static void vHello( void * pv )
{
    uint8_t i;
    ( void ) pv;

    for( i = 1; i <= 5; i++ )
    {
        con_puts( "[tick " ); con_putu( xTaskGetTickCount() );
        con_puts( "] hello " ); con_putu( i ); con_puts( "\n" );
        vTaskDelay( pdMS_TO_TICKS( 500 ) );     /* 5 ticks at 10 Hz */
    }

    /* Five lines, 500 ms apart: the tick count should have reached 25. */
    lesson_done( xTaskGetTickCount() >= 25 );
}

int main( void )
{
    board_init();
    con_puts( "FreeRTOS " tskKERNEL_VERSION_NUMBER " on 6502 (Atari 800): 01-hello\n" );

    xTaskCreate( vHello, "hello", configMINIMAL_STACK_SIZE, NULL, 1, NULL );
    vTaskStartScheduler();

    con_puts( "Scheduler failed to start\n" );
    lesson_done( 0 );
    return 0;
}

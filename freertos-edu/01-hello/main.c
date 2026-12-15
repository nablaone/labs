/* Lesson 01: the smallest FreeRTOS program.
 *
 * main() runs on the start-up stack from common/start.S. It creates one task
 * and starts the scheduler, which also creates the idle task and the timer
 * task, starts the CLINT tick, and jumps into the highest-priority task
 * (xPortStartFirstTask in portASM.S). vTaskStartScheduler() never returns
 * unless there wasn't enough heap for those tasks.
 *
 * vTaskDelay() blocks the task: the scheduler runs the idle task (wfi) until
 * the tick interrupt makes this task ready again. */
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"

static void vHello( void * pv )
{
    ( void ) pv;

    for( uint32_t i = 1; i <= 5; i++ )
    {
        uart_puts( "[tick " ); uart_putu( xTaskGetTickCount() );
        uart_puts( "] hello " ); uart_putu( i ); uart_puts( "\n" );
        vTaskDelay( pdMS_TO_TICKS( 200 ) );     /* 200 ticks at 1 kHz */
    }

    /* Five lines, 200 ms apart: the tick count should have reached ~1000. */
    lesson_done( xTaskGetTickCount() >= 1000 );
}

int main( void )
{
    uart_puts( "FreeRTOS " tskKERNEL_VERSION_NUMBER " on RV32 (QEMU virt): 01-hello\n" );

    xTaskCreate( vHello, "hello", configMINIMAL_STACK_SIZE, NULL, 1, NULL );
    vTaskStartScheduler();

    uart_puts( "Scheduler failed to start\n" );
    qemu_exit( 1 );
}

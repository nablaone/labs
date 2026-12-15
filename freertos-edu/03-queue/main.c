/* Lesson 03: passing data between tasks through a queue.
 *
 * xQueueSend copies the value into the queue; xQueueReceive copies it out.
 * The receiver blocks on the empty queue (portMAX_DELAY = forever), so it
 * uses no CPU until a value arrives. The sender has the higher priority, yet
 * the receiver runs right after each send: the sender then blocks in
 * vTaskDelayUntil, which wakes it at fixed 500 ms steps regardless of how long
 * the loop body took (vTaskDelay would drift). */
#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "board.h"

#define N_MESSAGES    5

static QueueHandle_t xQueue;

static void vSender( void * pv )
{
    ( void ) pv;
    TickType_t xLast = xTaskGetTickCount();

    for( uint32_t i = 1; i <= N_MESSAGES; i++ )
    {
        vTaskDelayUntil( &xLast, pdMS_TO_TICKS( 500 ) );
        xQueueSend( xQueue, &i, portMAX_DELAY );
    }

    vTaskDelete( NULL );                        /* a task must never return */
}

static void vReceiver( void * pv )
{
    ( void ) pv;
    uint32_t v, expected = 1;
    int ok = 1;

    while( expected <= N_MESSAGES )
    {
        xQueueReceive( xQueue, &v, portMAX_DELAY );
        uart_puts( "[tick " ); uart_putu( xTaskGetTickCount() );
        uart_puts( "] received " ); uart_putu( v ); uart_puts( "\n" );
        ok &= ( v == expected++ );              /* queues are FIFO */
    }

    lesson_done( ok );
}

int main( void )
{
    uart_puts( "FreeRTOS " tskKERNEL_VERSION_NUMBER " on RV32 (QEMU virt): 03-queue\n" );

    xQueue = xQueueCreate( 4, sizeof( uint32_t ) );
    configASSERT( xQueue );

    xTaskCreate( vSender, "send", configMINIMAL_STACK_SIZE, NULL, 2, NULL );
    xTaskCreate( vReceiver, "recv", configMINIMAL_STACK_SIZE, NULL, 1, NULL );
    vTaskStartScheduler();

    uart_puts( "Scheduler failed to start\n" );
    qemu_exit( 1 );
}

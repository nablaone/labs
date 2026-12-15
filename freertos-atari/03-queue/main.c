/* Lesson 03: a queue between two tasks on a 6502.
 *
 * The receiver blocks on the empty queue; each send wakes it. The sender has
 * the higher priority and uses xTaskDelayUntil for a fixed 500 ms period. */
#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "board.h"

#define N_MESSAGES    5

static QueueHandle_t xQueue;

static void vSender( void * pv )
{
    TickType_t xLast = xTaskGetTickCount();
    uint16_t i;
    ( void ) pv;

    for( i = 1; i <= N_MESSAGES; i++ )
    {
        xTaskDelayUntil( &xLast, pdMS_TO_TICKS( 500 ) );
        xQueueSend( xQueue, &i, portMAX_DELAY );
    }

    vTaskDelete( NULL );                        /* a task must never return */
}

static void vReceiver( void * pv )
{
    uint16_t v, expected = 1;
    int ok = 1;
    ( void ) pv;

    while( expected <= N_MESSAGES )
    {
        xQueueReceive( xQueue, &v, portMAX_DELAY );
        con_puts( "[tick " ); con_putu( xTaskGetTickCount() );
        con_puts( "] received " ); con_putu( v ); con_puts( "\n" );
        ok &= ( v == expected++ );              /* queues are FIFO */
    }

    lesson_done( ok );
}

int main( void )
{
    board_init();
    con_puts( "FreeRTOS " tskKERNEL_VERSION_NUMBER " on 6502 (Atari 800): 03-queue\n" );

    xQueue = xQueueCreate( 4, sizeof( uint16_t ) );
    configASSERT( xQueue );

    xTaskCreate( vSender, "send", configMINIMAL_STACK_SIZE, NULL, 2, NULL );
    xTaskCreate( vReceiver, "recv", configMINIMAL_STACK_SIZE, NULL, 1, NULL );
    vTaskStartScheduler();

    con_puts( "Scheduler failed to start\n" );
    lesson_done( 0 );
    return 0;
}

/* The clock task: once a second it moves the time on and has the clock face
 * redrawn. xTaskDelayUntil counts from the last wake-up, not from now, so the
 * time the task itself takes never adds up to an error. */
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"
#include "clock.h"

static daytime_t now;
static uint32_t uptime;

void vClockTask( void * pv )
{
    TickType_t last = xTaskGetTickCount();
    ( void ) pv;

    for( ;; )
    {
        xTaskDelayUntil( &last, pdMS_TO_TICKS( 1000 ) );
        taskENTER_CRITICAL();               /* the shell reads and sets these too */
        uptime++;
        if( ++now.s == 60 )
        {
            now.s = 0;
            if( ++now.m == 60 )
            {
                now.m = 0;
                if( ++now.h == 24 ) now.h = 0;
            }
        }
        board_show_time( now.h, now.m, now.s );
        taskEXIT_CRITICAL();
    }
}

void clock_get( daytime_t * t )
{
    taskENTER_CRITICAL();
    *t = now;
    taskEXIT_CRITICAL();
}

void clock_set( const daytime_t * t )
{
    taskENTER_CRITICAL();
    now = *t;
    board_show_time( now.h, now.m, now.s );
    taskEXIT_CRITICAL();
}

uint32_t clock_uptime( void )
{
    uint32_t v;

    taskENTER_CRITICAL();
    v = uptime;
    taskEXIT_CRITICAL();
    return v;
}

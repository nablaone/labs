/* Lesson 04: an interrupt-driven UART receiver, split Linux-style into a
 * top half and a bottom half.
 *
 * Top half: freertos_risc_v_application_interrupt_handler(), a strong
 * definition that replaces the port's weak one. The port's trap handler calls
 * it on the ISR stack for every interrupt except the timer tick. It claims the
 * interrupt from the PLIC, empties the UART FIFO into a stream buffer, and
 * completes the claim.
 *
 * Bottom half: vUartRxTask, an ordinary task that blocks on the stream buffer
 * and runs a tiny shell. `make test` types the lines from test.in. */
#include "FreeRTOS.h"
#include "task.h"
#include "stream_buffer.h"
#include "board.h"

static int str_eq( const char * a, const char * b ) { while( *a && *a == *b ) { a++; b++; } return *a == *b; }

/* ------------------------------------------------------------------------ */
/* UART receive: top half (ISR) and bottom half (task)                       */
/* ------------------------------------------------------------------------ */

static StreamBufferHandle_t xRxStream;      /* ISR -> task byte pipe */
static volatile uint32_t ulRxDropped;       /* bytes lost because the stream was full */

/* Top half. Called by the port's trap handler for every interrupt except the
 * timer tick, on the ISR stack, with interrupts disabled. Do the minimum:
 * empty the UART so it lowers its IRQ line, and hand the bytes to the task. */
void freertos_risc_v_application_interrupt_handler( uint32_t mcause )
{
    if( mcause != ( MCAUSE_INTERRUPT | MCAUSE_MACHINE_EXTERNAL ) )
    {
        return;
    }

    BaseType_t xWoken = pdFALSE;
    uint32_t irq = PLIC_CLAIM_CTX0;             /* which device? (also marks it in service) */

    if( irq == UART0_IRQ )
    {
        uint8_t buf[ 16 ];                      /* the UART FIFO holds 16 bytes */
        size_t n = 0;

        while( UART0[ UART_LSR ] & UART_LSR_DR )
        {
            buf[ n++ ] = UART0[ UART_RBR ];     /* reading RBR clears the interrupt */
            if( n == sizeof( buf ) )
            {
                ulRxDropped += n - xStreamBufferSendFromISR( xRxStream, buf, n, &xWoken );
                n = 0;
            }
        }
        if( n > 0 )
        {
            ulRxDropped += n - xStreamBufferSendFromISR( xRxStream, buf, n, &xWoken );
        }
    }

    if( irq != 0 )
    {
        PLIC_CLAIM_CTX0 = irq;                  /* complete: allow this source again */
    }

    /* If the send woke a task with higher priority than the interrupted one,
     * switch to it as the trap handler returns. */
    portYIELD_FROM_ISR( xWoken );
}

static void uart_rx_irq_init( void )
{
    UART0[ UART_FCR ] = UART_FCR_ENABLE | UART_FCR_CLEAR;
    UART0[ UART_MCR ] = UART_MCR_OUT2;
    UART0[ UART_IER ] = UART_IER_RDA;

    PLIC_PRIORITY( UART0_IRQ ) = 1;             /* 0 would mean "never" */
    PLIC_THRESHOLD_CTX0 = 0;                    /* accept any priority above 0 */
    PLIC_ENABLE_CTX0 |= 1UL << UART0_IRQ;

    /* mie.MEIE and mstatus.MIE are switched on by the port when the scheduler
     * starts, so no interrupt can arrive before then. */
}

/* Bottom half. A normal task: may block, take its time, and print. */
#define LINE_MAX    64

static void vUartRxTask( void * pv )
{
    ( void ) pv;
    char line[ LINE_MAX ];
    size_t len = 0;
    uint8_t buf[ 16 ];

    uart_puts( "\nType 'help' and press Enter.\n> " );

    for( ;; )
    {
        /* Sleep until the ISR has put at least one byte in the stream. */
        size_t n = xStreamBufferReceive( xRxStream, buf, sizeof( buf ), portMAX_DELAY );

        for( size_t i = 0; i < n; i++ )
        {
            char c = ( char ) buf[ i ];

            if( ( c == '\r' ) || ( c == '\n' ) )
            {
                line[ len ] = 0;
                uart_puts( "\n" );

                if( str_eq( line, "help" ) )
                {
                    uart_puts( "commands: help, ticks, tasks, stats, exit\n" );
                }
                else if( str_eq( line, "ticks" ) )
                {
                    uart_puts( "tick count: " ); uart_putu( xTaskGetTickCount() ); uart_puts( "\n" );
                }
                else if( str_eq( line, "tasks" ) )
                {
                    uart_puts( "tasks running: " ); uart_putu( uxTaskGetNumberOfTasks() ); uart_puts( "\n" );
                }
                else if( str_eq( line, "stats" ) )
                {
                    uart_puts( "rx task stack free (words): " ); uart_putu( uxTaskGetStackHighWaterMark( NULL ) );
                    uart_puts( "\nheap free (bytes): " ); uart_putu( xPortGetFreeHeapSize() );
                    uart_puts( "\nrx bytes dropped: " ); uart_putu( ulRxDropped ); uart_puts( "\n" );
                }
                else if( str_eq( line, "exit" ) )
                {
                    uart_puts( "bye\n" );
                    qemu_exit( 0 );
                }
                else if( len > 0 )
                {
                    uart_puts( "unknown command: " ); uart_puts( line ); uart_puts( "\n" );
                }

                len = 0;
                uart_puts( "> " );
            }
            else if( ( c == 0x7F ) || ( c == 0x08 ) )   /* backspace / delete */
            {
                if( len > 0 ) { len--; uart_puts( "\b \b" ); }
            }
            else if( ( c >= 0x20 ) && ( c < 0x7F ) && ( len < LINE_MAX - 1 ) )
            {
                line[ len++ ] = c;
                char echo[ 2 ] = { c, 0 };
                uart_puts( echo );   /* the terminal is in raw mode: echo it ourselves */
            }
        }
    }
}

int main( void )
{
    uart_puts( "FreeRTOS " tskKERNEL_VERSION_NUMBER " on RV32 (QEMU virt): 04-uart-irq\n" );

    xRxStream = xStreamBufferCreate( 128, 1 );  /* wake the reader as soon as 1 byte arrives */
    configASSERT( xRxStream );

    /* Highest application priority: typed keys are handled straight after the ISR. */
    xTaskCreate( vUartRxTask, "uart_rx", configMINIMAL_STACK_SIZE * 2, NULL, 3, NULL );

    uart_rx_irq_init();
    vTaskStartScheduler();

    uart_puts( "Scheduler failed to start\n" );
    qemu_exit( 1 );
    return 0;
}

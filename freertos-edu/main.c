#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "stream_buffer.h"

/* ------------------------------------------------------------------------ */
/* QEMU 'virt' devices                                                       */
/* ------------------------------------------------------------------------ */

/* NS16550A UART. Registers are 1 byte apart. */
#define UART0           ( ( volatile uint8_t * ) 0x10000000UL )
#define UART_RBR        0       /* read:  receive buffer           */
#define UART_THR        0       /* write: transmit holding         */
#define UART_IER        1       /* interrupt enable                */
#define UART_FCR        2       /* write: FIFO control             */
#define UART_MCR        4       /* modem control                   */
#define UART_LSR        5       /* line status                     */
#define UART_IER_RDA    0x01    /* interrupt on "received data available" */
#define UART_FCR_ENABLE 0x01    /* enable the 16-byte FIFOs        */
#define UART_FCR_CLEAR  0x06    /* clear RX and TX FIFOs           */
#define UART_MCR_OUT2   0x08    /* gates the IRQ line on real 16550s */
#define UART_LSR_DR     0x01    /* data ready                      */
#define UART_LSR_THRE   0x20    /* transmit holding register empty */
#define UART0_IRQ       10      /* PLIC source number on 'virt'    */

/* PLIC. Context 0 = hart 0, machine mode. */
#define PLIC_BASE                0x0C000000UL
#define PLIC_PRIORITY( irq )     ( *( volatile uint32_t * ) ( PLIC_BASE + 4UL * ( irq ) ) )
#define PLIC_ENABLE_CTX0         ( *( volatile uint32_t * ) ( PLIC_BASE + 0x2000UL ) )  /* sources 0-31 */
#define PLIC_THRESHOLD_CTX0      ( *( volatile uint32_t * ) ( PLIC_BASE + 0x200000UL ) )
#define PLIC_CLAIM_CTX0          ( *( volatile uint32_t * ) ( PLIC_BASE + 0x200004UL ) )

#define MCAUSE_INTERRUPT         0x80000000UL
#define MCAUSE_MACHINE_EXTERNAL  11

/* ------------------------------------------------------------------------ */
/* UART output (polled, task context only)                                   */
/* ------------------------------------------------------------------------ */

static void uart_putc( char c )
{
    while( ( UART0[ UART_LSR ] & UART_LSR_THRE ) == 0 ) { }
    UART0[ UART_THR ] = ( uint8_t ) c;
}

static void uart_puts( const char * s )
{
    taskENTER_CRITICAL();   /* keep lines from different tasks from interleaving */
    while( *s ) { if( *s == '\n' ) uart_putc( '\r' ); uart_putc( *s++ ); }
    taskEXIT_CRITICAL();
}

static void uart_putu( uint32_t v )
{
    char buf[ 11 ]; int i = 10; buf[ i ] = 0;
    do { buf[ --i ] = ( char ) ( '0' + v % 10 ); v /= 10; } while( v );
    uart_puts( &buf[ i ] );
}

/* Exit QEMU through the SiFive test device. */
static void qemu_exit( uint32_t code )
{
    *( volatile uint32_t * ) 0x00100000UL = ( code << 16 ) | ( code ? 0x3333 : 0x5555 );
    for( ;; ) { }
}

/* Freestanding build: the kernel needs these from libc. */
void * memset( void * d, int c, size_t n ) { uint8_t * p = d; while( n-- ) *p++ = ( uint8_t ) c; return d; }
void * memcpy( void * d, const void * s, size_t n ) { uint8_t * p = d; const uint8_t * q = s; while( n-- ) *p++ = *q++; return d; }
int memcmp( const void * a, const void * b, size_t n ) { const uint8_t * p = a, * q = b; for( ; n; n--, p++, q++ ) if( *p != *q ) return *p - *q; return 0; }
size_t strlen( const char * s ) { size_t n = 0; while( s[ n ] ) n++; return n; }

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

/* ------------------------------------------------------------------------ */
/* Queue demo from before: five messages, then the tasks just stay idle      */
/* ------------------------------------------------------------------------ */

static QueueHandle_t xQueue;

static void vSender( void * pv )
{
    ( void ) pv;
    TickType_t xLast = xTaskGetTickCount();
    for( uint32_t i = 1; i <= 5; i++ )
    {
        vTaskDelayUntil( &xLast, pdMS_TO_TICKS( 500 ) );
        xQueueSend( xQueue, &i, portMAX_DELAY );
    }
    vTaskDelete( NULL );
}

static void vReceiver( void * pv )
{
    ( void ) pv;
    uint32_t v;
    for( ;; )
    {
        xQueueReceive( xQueue, &v, portMAX_DELAY );
        uart_puts( "[tick " ); uart_putu( xTaskGetTickCount() );
        uart_puts( "] received " ); uart_putu( v ); uart_puts( "\n" );
    }
}

/* ------------------------------------------------------------------------ */

int main( void )
{
    uart_puts( "FreeRTOS " tskKERNEL_VERSION_NUMBER " on RV32 (QEMU virt)\n" );

    xQueue = xQueueCreate( 4, sizeof( uint32_t ) );
    xRxStream = xStreamBufferCreate( 128, 1 );  /* wake the reader as soon as 1 byte arrives */
    configASSERT( xQueue && xRxStream );

    xTaskCreate( vSender, "send", configMINIMAL_STACK_SIZE, NULL, 2, NULL );
    xTaskCreate( vReceiver, "recv", configMINIMAL_STACK_SIZE, NULL, 1, NULL );
    /* Highest application priority: typed keys are handled straight after the ISR. */
    xTaskCreate( vUartRxTask, "uart_rx", configMINIMAL_STACK_SIZE * 2, NULL, 3, NULL );

    uart_rx_irq_init();
    vTaskStartScheduler();

    uart_puts( "Scheduler failed to start\n" );
    qemu_exit( 1 );
    return 0;
}

void vAssertCalled( const char * file, int line )
{
    taskDISABLE_INTERRUPTS();
    uart_puts( "ASSERT " ); uart_puts( file ); uart_puts( ":" ); uart_putu( ( uint32_t ) line ); uart_puts( "\n" );
    qemu_exit( 2 );
}

void vApplicationMallocFailedHook( void ) { uart_puts( "malloc failed\n" ); qemu_exit( 3 ); }
void vApplicationStackOverflowHook( TaskHandle_t t, char * n ) { ( void ) t; uart_puts( "stack overflow: " ); uart_puts( n ); uart_puts( "\n" ); qemu_exit( 4 ); }

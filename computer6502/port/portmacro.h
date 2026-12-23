/* FreeRTOS port for the 6502, compiled with cc65.
 *
 * Types are as small as the kernel allows: an 8-bit CPU with 16-bit pointers.
 * See port.c for how a task's context is saved. */
#ifndef PORTMACRO_H
#define PORTMACRO_H

#include <stdint.h>

#define portCHAR            char
#define portSHORT           short
#define portLONG            long
#define portSTACK_TYPE      uint8_t
#define portBASE_TYPE       signed char

typedef portSTACK_TYPE      StackType_t;
typedef signed char         BaseType_t;
typedef unsigned char       UBaseType_t;

#if ( configTICK_TYPE_WIDTH_IN_BITS == TICK_TYPE_WIDTH_16_BITS )
    typedef uint16_t TickType_t;
    #define portMAX_DELAY    ( TickType_t ) 0xffffU
#else
    #error "Use configTICK_TYPE_WIDTH_IN_BITS = TICK_TYPE_WIDTH_16_BITS"
#endif
#define portTICK_TYPE_IS_ATOMIC     0       /* 16-bit reads take two instructions */

#define portSTACK_GROWTH            ( -1 )
#define portTICK_PERIOD_MS          ( ( TickType_t ) 1000 / configTICK_RATE_HZ )
#define portBYTE_ALIGNMENT          1
#define portPOINTER_SIZE_TYPE       uint16_t
#define portNOP()                   __asm__( "nop" )

/* Interrupts: sei/cli mask IRQs. This computer has no NMI. */
#define portDISABLE_INTERRUPTS()    __asm__( "sei" )
#define portENABLE_INTERRUPTS()     __asm__( "cli" )

uint8_t ucPortSetMask( void );              /* sei; returns the old P */
void __fastcall__ vPortClearMask( uint8_t p );      /* back to the old I flag */
#define portSET_INTERRUPT_MASK()        ucPortSetMask()
#define portCLEAR_INTERRUPT_MASK( x )   vPortClearMask( ( uint8_t ) ( x ) )

/* Two cores. Masking interrupts only stops this core, so a critical section also
 * takes two locks (port/smp.s), which the kernel does in vTaskEnterCritical. The
 * nesting count is in zero page, so each core has its own. (It is always 0 when
 * tasks switch, and the kernel only asks for its own core's.)
 *   ISR lock   the kernel's lists; interrupt handlers take only this one
 *   task lock  held while the scheduler is suspended, too; always taken first */
uint8_t smp_core( void );
void smp_init( void );
void __fastcall__ smp_take( uint8_t lock );
void __fastcall__ smp_give( uint8_t lock );
#define portGET_CORE_ID()               ( ( BaseType_t ) smp_core() )
#define portGET_ISR_LOCK( core )        smp_take( 0 )
#define portRELEASE_ISR_LOCK( core )    smp_give( 0 )
#define portGET_TASK_LOCK( core )       smp_take( 1 )
#define portRELEASE_TASK_LOCK( core )   smp_give( 1 )
extern uint8_t port_nesting;
#pragma zpsym( "port_nesting" )
#define portCRITICAL_NESTING_IN_TCB     0
#define portGET_CRITICAL_NESTING_COUNT( core )          ( port_nesting )
#define portSET_CRITICAL_NESTING_COUNT( core, n )       ( port_nesting = ( n ) )
#define portINCREMENT_CRITICAL_NESTING_COUNT( core )    ( ++port_nesting )
#define portDECREMENT_CRITICAL_NESTING_COUNT( core )    ( --port_nesting )
void vTaskEnterCritical( void );
void vTaskExitCritical( void );
UBaseType_t vTaskEnterCriticalFromISR( void );
void vTaskExitCriticalFromISR( UBaseType_t x );
void vTaskYieldWithinAPI( void );
#define portENTER_CRITICAL()                vTaskEnterCritical()
#define portEXIT_CRITICAL()                 vTaskExitCritical()
#define portENTER_CRITICAL_FROM_ISR()       vTaskEnterCriticalFromISR()
#define portEXIT_CRITICAL_FROM_ISR( x )     vTaskExitCriticalFromISR( x )

/* Make the other core switch tasks: ring its doorbell (rtl/wb_intc.v). */
void __fastcall__ vPortYieldCore( uint8_t core );
#define portYIELD_CORE( core )          vPortYieldCore( ( uint8_t ) ( core ) )

/* Yield: save this task, pick the next one, restore it (portasm.s).
 * portYIELD_WITHIN_API is defined directly: cc65 2.18 doesn't expand the
 * kernel's default (an object-like alias of the function-like portYIELD). */
void vPortYield( void );
void vPortWait( void );                     /* sleep until an interrupt */
#define portYIELD()                 vPortYield()
#define portYIELD_WITHIN_API()      vTaskYieldWithinAPI()
#define portYIELD_FROM_ISR( x )     do { if( x ) vPortYield(); } while( 0 )
#define portEND_SWITCHING_ISR( x )  portYIELD_FROM_ISR( x )

#define portTASK_FUNCTION_PROTO( vFunction, pvParameters )    void vFunction( void * pvParameters )
#define portTASK_FUNCTION( vFunction, pvParameters )          void vFunction( void * pvParameters )

#endif /* PORTMACRO_H */

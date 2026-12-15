/* FreeRTOS port for the Atari 800 (6502), compiled with cc65.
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

/* Interrupts. sei/cli mask IRQs only: the OS's vertical-blank NMI still runs,
 * but it never touches tasks, so the kernel doesn't care. */
#define portDISABLE_INTERRUPTS()    __asm__( "sei" )
#define portENABLE_INTERRUPTS()     __asm__( "cli" )

/* Critical sections nest on the hardware stack, like the AVR port: enter
 * pushes the processor status (with the old I flag) and masks IRQs; exit pulls
 * it back. Every enter must be matched by an exit in the same function, which
 * is how the kernel uses them. A task that yields inside a critical section
 * takes the pushed byte with it: it is part of its saved hardware stack. */
#define portENTER_CRITICAL()        do { __asm__( "php" ); __asm__( "sei" ); } while( 0 )
#define portEXIT_CRITICAL()         do { __asm__( "plp" ); } while( 0 )

/* Yield: save this task, pick the next one, restore it (portasm.s).
 * portYIELD_WITHIN_API is defined directly: cc65 2.18 doesn't expand the
 * kernel's default (an object-like alias of the function-like portYIELD). */
void vPortYield( void );
#define portYIELD()                 vPortYield()
#define portYIELD_WITHIN_API()      vPortYield()
#define portYIELD_FROM_ISR( x )     do { if( x ) vPortYield(); } while( 0 )
#define portEND_SWITCHING_ISR( x )  portYIELD_FROM_ISR( x )

#define portTASK_FUNCTION_PROTO( vFunction, pvParameters )    void vFunction( void * pvParameters )
#define portTASK_FUNCTION( vFunction, pvParameters )          void vFunction( void * pvParameters )

#endif /* PORTMACRO_H */

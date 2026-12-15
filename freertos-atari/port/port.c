/* FreeRTOS port for the Atari 800 (6502), compiled with cc65: the C half.
 *
 * A running cc65 task has state in three places:
 *   1. the CPU registers A X Y P and PC,
 *   2. the hardware stack, page $0100: return addresses and pushed bytes.
 *      There is only one, shared by everybody;
 *   3. the cc65 runtime's 26 zero-page bytes: the C stack pointer `sp`, plus
 *      temporaries (ptr1-4, tmp1-4, sreg, regsave, regbank) that may be in use
 *      at the instruction where a tick interrupts the task.
 * The task's C stack (locals and arguments) is the stack FreeRTOS allocated
 * for it; `sp` points into it.
 *
 * On a switch, portasm.s copies 1 and 2 (the whole used part of page $0100,
 * from S+1 to $01FF, which then includes A X Y P PC) and 3 onto the task's own
 * C stack, below `sp`, and stores the address in the TCB's first field,
 * pxTopOfStack. Restoring copies them back: the next task gets the whole
 * hardware stack page to itself.
 *
 * Saved context, at ascending addresses from pxTopOfStack:
 *     [26 zero-page bytes, sp first] [n] [n hardware-stack bytes] [C stack...]
 * The hardware-stack bytes are, from the top of the stack (S+1) down:
 *     Y X A P PCL PCH [whatever the task had pushed before]
 * which is exactly an IRQ frame (P PCL PCH, pushed by the CPU; A, pushed by
 * the OS's IRQ dispatcher) plus X and Y, so restore ends with pla/rti.
 *
 * The tick is POKEY timer 2 with channels 1+2 joined into a 16-bit counter
 * clocked at 64 kHz, at configTICK_RATE_HZ. */
#include "FreeRTOS.h"
#include "task.h"

#define ZP_CONTEXT_SIZE     26      /* zpspace in cc65's zeropage.inc */
#define HW_FRAME_SIZE       8       /* Y X A P PCL PCH + exit address */
#define P_INITIAL           0x20    /* bit 5 always reads 1; I clear: IRQs on */

/* POKEY and OS locations. */
#define POKMSK      ( *( volatile uint8_t * ) 0x0010 )   /* OS shadow of IRQEN */
#define VTIMR2      ( *( void * volatile * ) 0x0212 )   /* OS vector: timer 2 IRQ */
#define AUDF1       ( *( volatile uint8_t * ) 0xD200 )
#define AUDC1       ( *( volatile uint8_t * ) 0xD201 )
#define AUDF2       ( *( volatile uint8_t * ) 0xD202 )
#define AUDC2       ( *( volatile uint8_t * ) 0xD203 )
#define AUDCTL      ( *( volatile uint8_t * ) 0xD208 )
#define STIMER      ( *( volatile uint8_t * ) 0xD209 )
#define IRQEN       ( *( volatile uint8_t * ) 0xD20E )
#define AUDCTL_JOIN12   0x10        /* channel 2 counts channel 1's underflows */
#define IRQ_TIMER2      0x02

/* In portasm.s */
void vPortTickISR( void );
void vPortStartFirstTask( void );

static void prvTaskExitError( void )
{
    /* A task function returned: not allowed, use vTaskDelete( NULL ). */
    vAssertCalled( __FILE__, __LINE__ );
    for( ;; ) { }
}

StackType_t * pxPortInitialiseStack( StackType_t * pxTopOfStack,
                                     TaskFunction_t pxCode,
                                     void * pvParameters )
{
    uint8_t * cstack = ( uint8_t * ) pxTopOfStack + 1;   /* cc65 sp: last pushed byte; empty = one past */
    uint8_t * hw = cstack - HW_FRAME_SIZE;
    uint8_t * ctx = hw - 1 - ZP_CONTEXT_SIZE;
    uint16_t code = ( uint16_t ) pxCode;
    uint16_t param = ( uint16_t ) pvParameters;
    uint16_t exit = ( uint16_t ) prvTaskExitError - 1;  /* rts adds 1 */
    uint8_t i;

    /* cc65 functions are __fastcall__: the last (here the only) argument
     * arrives in A (low) and X (high). */
    hw[ 0 ] = 0;                        /* Y */
    hw[ 1 ] = param >> 8;               /* X */
    hw[ 2 ] = param & 0xff;             /* A */
    hw[ 3 ] = P_INITIAL;                /* P   } popped by rti */
    hw[ 4 ] = code & 0xff;              /* PCL } */
    hw[ 5 ] = code >> 8;                /* PCH } */
    hw[ 6 ] = exit & 0xff;              /* "returned to" by the task function's rts */
    hw[ 7 ] = exit >> 8;

    ctx[ ZP_CONTEXT_SIZE ] = HW_FRAME_SIZE;

    for( i = 0; i < ZP_CONTEXT_SIZE; i++ )
    {
        ctx[ i ] = 0;
    }
    ctx[ 0 ] = ( uint16_t ) cstack & 0xff;  /* sp: the task's own C stack */
    ctx[ 1 ] = ( uint16_t ) cstack >> 8;

    return ( StackType_t * ) ctx;
}

BaseType_t xPortStartScheduler( void )
{
    uint16_t div = ( configPOKEY_CLOCK_HZ / configTICK_RATE_HZ ) - 1;

    /* Interrupts are already disabled by vTaskStartScheduler(). */
    VTIMR2 = ( void * ) vPortTickISR;
    AUDCTL = AUDCTL_JOIN12;             /* 64 kHz clock, 16-bit channels 1+2 */
    AUDC1 = 0;                          /* silent: only the counter matters */
    AUDC2 = 0;
    AUDF1 = div & 0xff;
    AUDF2 = div >> 8;
    STIMER = 0;                         /* restart the counters */
    POKMSK |= IRQ_TIMER2;
    IRQEN = POKMSK;

    vPortStartFirstTask();              /* never returns */
    return pdFALSE;
}

void vPortEndScheduler( void )
{
    POKMSK &= ( uint8_t ) ~IRQ_TIMER2;
    IRQEN = POKMSK;
}

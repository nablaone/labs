/* FreeRTOS port for two 6502 cores, compiled with cc65: the C half. It started as
 * the one-core port of ../freertos-atari.
 *
 * A running cc65 task has state in three places:
 *   1. the CPU registers A X Y P and PC,
 *   2. the hardware stack, page $0100: return addresses and pushed bytes.
 *      Each core has one, shared by all tasks that run there;
 *   3. the cc65 runtime's 26 zero-page bytes: the C stack pointer `sp`, plus
 *      temporaries (ptr1-4, tmp1-4, sreg, regsave, regbank) that may be in use
 *      at the instruction where a tick interrupts the task. And jmpvec, with
 *      which cc65 calls function pointers (fw/crt0.s).
 * The task's C stack (locals and arguments) is the stack FreeRTOS allocated
 * for it; `sp` points into it.
 *
 * On a switch, portasm.s copies 1 and 2 (the whole used part of page $0100,
 * from S+1 to $01FF, which then includes A X Y P PC) and 3 onto the task's own
 * C stack, below `sp`, and stores the address in the TCB's first field,
 * pxTopOfStack. Restoring copies them back: the next task gets the whole
 * hardware stack page to itself. Zero page and page $0100 are private to each core
 * (rtl/cpu6502_wb.v), the task's stack is shared RAM: a task can stop on one core
 * and go on on the other.
 *
 * Saved context, at ascending addresses from pxTopOfStack:
 *     [26 zero-page bytes, sp first] [n] [n hardware-stack bytes] [C stack...]
 * The hardware-stack bytes are, from the top of the stack (S+1) down:
 *     jmpvec (high, low) Y X A P PCL PCH [whatever the task had pushed before]
 * which is exactly an IRQ frame (P PCL PCH, pushed by the CPU) plus registers,
 * so restore ends with pla/rti.
 *
 * The tick is the computer's own timer (rtl/wb_timer.v), at configTICK_RATE_HZ. It
 * interrupts core 0, as the UART does; core 1 only gets doorbells from core 0. */
#include "FreeRTOS.h"
#include "task.h"
#include "hw.h"

#define ZP_CONTEXT_SIZE     26      /* zpspace in cc65's zeropage.inc */
#define HW_FRAME_SIZE       10      /* jmpvec Y X A P PCL PCH + exit address */
#define P_INITIAL           0x20    /* bit 5 always reads 1; I clear: IRQs on */

/* In portasm.s */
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
    hw[ 0 ] = 0;                        /* jmpvec */
    hw[ 1 ] = 0;
    hw[ 2 ] = 0;                        /* Y */
    hw[ 3 ] = param >> 8;               /* X */
    hw[ 4 ] = param & 0xff;             /* A */
    hw[ 5 ] = P_INITIAL;                /* P   } popped by rti */
    hw[ 6 ] = code & 0xff;              /* PCL } */
    hw[ 7 ] = code >> 8;                /* PCH } */
    hw[ 8 ] = exit & 0xff;              /* "returned to" by the task function's rts */
    hw[ 9 ] = exit >> 8;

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
    uint32_t period = configCPU_CLOCK_HZ / configTICK_RATE_HZ - 1;

    /* Interrupts are already disabled by vTaskStartScheduler(). The kernel uses the
     * locks from now on. */
    smp_init();
    TIM_PERIOD_L = ( uint8_t ) period;
    TIM_PERIOD_M = ( uint8_t ) ( period >> 8 );
    TIM_PERIOD_H = ( uint8_t ) ( period >> 16 );
    TIM_ACK = 0;
    TIM_CTRL = TIM_RUN;
    UART_IER = IER_RX;
    INT_ENABLE( 0 ) = INT_UART | INT_TIMER | INT_BELL;
    SYS_CORES = CORES_BOTH;             /* core 1 comes up in core1_main() */

    vPortStartFirstTask();              /* never returns */
    return pdFALSE;
}

/* Core 1 starts here (fw/crt0.s), when the scheduler is ready. The kernel has
 * already given it a task: its idle task. */
void core1_main( void )
{
    INT_ENABLE( 1 ) = INT_BELL;
    vPortStartFirstTask();
}

/* The idle tasks sleep, off the bus, until the next interrupt. Nothing can be
 * missed: an interrupt that readies a task switches to it right away. Core 1 wakes
 * up at every tick, too: the two idle tasks have the same priority, so the kernel
 * makes them take turns. (The first one frees the memory of deleted tasks.) */
void vApplicationIdleHook( void )        { vPortWait(); }
void vApplicationPassiveIdleHook( void ) { vPortWait(); }

void vPortEndScheduler( void )
{
    TIM_CTRL = 0;
    UART_IER = 0;
}

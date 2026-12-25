/* The computer's I/O registers. See rtl/ for what each one does. */
#ifndef HW_H
#define HW_H
#include <stdint.h>

#define REG( a )        ( *( volatile uint8_t * ) ( a ) )

/* UART, 16550 layout */
#define UART_DATA       REG( 0xF000 )
#define UART_DLL        REG( 0xF000 )       /* with LCR_DLAB set */
#define UART_IER        REG( 0xF001 )
#define UART_DLM        REG( 0xF001 )       /* with LCR_DLAB set */
#define UART_LCR        REG( 0xF003 )
#define UART_LSR        REG( 0xF005 )
#define IER_RX          0x01
#define LCR_8N1         0x03
#define LCR_DLAB        0x80
#define LSR_DR          0x01
#define LSR_THRE        0x20
#define LSR_TEMT        0x40
#define UART_DIVISOR    14                  /* 25.2 MHz / 16 / 14 = 112500: 2.3 % below 115200 */

/* GPU: only the display task uses it */
#define GPU_X0L         REG( 0xF100 )
#define GPU_WAITING     REG( 0xF100 )       /* read: commands in the FIFO */
#define GPU_X0H         REG( 0xF101 )
#define GPU_Y0          REG( 0xF102 )
#define GPU_X1L         REG( 0xF103 )
#define GPU_X1H         REG( 0xF104 )
#define GPU_Y1_LINE     REG( 0xF105 )
#define GPU_STATUS      REG( 0xF106 )
#define GPU_CHAR        REG( 0xF109 )
#define GPU_MODE        REG( 0xF10A )
#define GPU_COLOR       REG( 0xF10B )       /* RRRGGGBB, for what is drawn from now on */
#define GPU_BACK        REG( 0xF10C )       /* background, erasing and the border */
#define GPU_BUSY        0x02
#define MODE_OPAQUE     0x01
#define MODE_ERASE      0x02

/* Timer */
#define TIM_PERIOD_L    REG( 0xF200 )
#define TIM_PERIOD_M    REG( 0xF201 )
#define TIM_PERIOD_H    REG( 0xF202 )
#define TIM_CTRL        REG( 0xF203 )
#define TIM_ACK         REG( 0xF204 )
#define TIM_COUNT( n )  REG( 0xF208 + ( n ) )
#define TIM_RUN         0x01
#define TIM_PENDING     0x80

/* Interrupt controller: n = core */
#define INT_ENABLE( n ) REG( 0xF400 + ( n ) )
#define INT_ACTIVE( n ) REG( 0xF402 + ( n ) )
#define INT_RING        REG( 0xF404 )       /* bit n: interrupt core n */
#define INT_ANSWER      REG( 0xF405 )       /* bit n: core n's doorbell is answered */
#define INT_UART        0x01
#define INT_TIMER       0x02
#define INT_BELL        0x04

/* System control */
#define SYS_CORES       REG( 0xF300 )
#define SYS_LEDS        REG( 0xF301 )
#define SYS_RESET       REG( 0xF302 )
#define CORES_BOTH      0x03
#define RESET_KEY       0xA5
#endif

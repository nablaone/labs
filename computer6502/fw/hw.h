/* The computer's I/O registers. See rtl/ for what each one does. */
#ifndef HW_H
#define HW_H
#include <stdint.h>

#define REG( a )        ( *( volatile uint8_t * ) ( a ) )

/* UART, 16550 layout */
#define UART_DATA       REG( 0x6000 )
#define UART_DLL        REG( 0x6000 )       /* with LCR_DLAB set */
#define UART_IER        REG( 0x6001 )
#define UART_DLM        REG( 0x6001 )       /* with LCR_DLAB set */
#define UART_LCR        REG( 0x6003 )
#define UART_LSR        REG( 0x6005 )
#define IER_RX          0x01
#define LCR_8N1         0x03
#define LCR_DLAB        0x80
#define LSR_DR          0x01
#define LSR_THRE        0x20
#define LSR_TEMT        0x40
#define UART_DIVISOR    14                  /* 25.2 MHz / 16 / 14 = 112500: 2.3 % below 115200 */

/* GPU: only core 1 uses it */
#define GPU_X0L         REG( 0x6100 )
#define GPU_WAITING     REG( 0x6100 )       /* read: commands in the FIFO */
#define GPU_X0H         REG( 0x6101 )
#define GPU_Y0          REG( 0x6102 )
#define GPU_X1L         REG( 0x6103 )
#define GPU_X1H         REG( 0x6104 )
#define GPU_Y1_LINE     REG( 0x6105 )
#define GPU_STATUS      REG( 0x6106 )
#define GPU_CHAR        REG( 0x6109 )
#define GPU_MODE        REG( 0x610A )
#define GPU_BUSY        0x02
#define MODE_OPAQUE     0x01
#define MODE_ERASE      0x02

/* Timer */
#define TIM_PERIOD_L    REG( 0x6200 )
#define TIM_PERIOD_M    REG( 0x6201 )
#define TIM_PERIOD_H    REG( 0x6202 )
#define TIM_CTRL        REG( 0x6203 )
#define TIM_ACK         REG( 0x6204 )
#define TIM_COUNT( n )  REG( 0x6208 + ( n ) )
#define TIM_RUN         0x01
#define TIM_PENDING     0x80

/* System control */
#define SYS_CORES       REG( 0x6300 )
#define SYS_LEDS        REG( 0x6301 )
#define SYS_RESET       REG( 0x6302 )
#define CORES_BOTH      0x03
#define RESET_KEY       0xA5
#endif

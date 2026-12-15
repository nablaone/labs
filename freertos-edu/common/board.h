/* QEMU 'virt' board support shared by all lessons: device addresses,
 * polled UART output, and a way to exit QEMU with a status code. */
#pragma once
#include <stdint.h>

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

/* SiFive test device: a write ends the simulation. */
#define TEST_DEVICE              ( ( volatile uint32_t * ) 0x00100000UL )

/* Polled output. uart_puts is atomic per call (lines from different tasks
 * don't interleave) and turns '\n' into "\r\n". Task context or before the
 * scheduler starts; not from an ISR. */
void uart_putc( char c );
void uart_puts( const char * s );
void uart_putu( uint32_t v );

/* Exit QEMU. Its exit status becomes `code`; 0 means success to `make test`. */
void qemu_exit( uint32_t code ) __attribute__( ( noreturn ) );

/* Print PASS or FAIL and exit QEMU with 0 or 1. */
void lesson_done( int ok ) __attribute__( ( noreturn ) );

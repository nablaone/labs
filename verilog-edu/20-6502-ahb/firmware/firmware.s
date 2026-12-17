; Firmware for the 6502 AHB/APB SoC (ca65 assembler, cc65 toolchain).
; Lesson 16's program without the video: the bus changed, the program didn't -
; the CPU cannot tell Wishbone from AHB.
;
; Runs straight from the SPI flash ("execute in place"), through the cache. It
;   - sets up the 16550 UART (on APB) and prints a greeting,
;   - builds the 200-entry row table three times - cache off, cache cold
;     (just flushed), cache warm - writing CACHE_CTRL before and after each
;     run, so the testbench can time them; prints the cache's counters,
;   - enables the UART's receive interrupt and waits for a key.

; ---- hardware ----------------------------------------------------------------
UART      = $D200          ; 16550 registers
UART_RBR  = UART+0         ; read: received byte          (DLAB = 0)
UART_THR  = UART+0         ; write: byte to send          (DLAB = 0)
UART_DLL  = UART+0         ; baud divisor, low            (DLAB = 1)
UART_IER  = UART+1         ; interrupt enable             (DLAB = 0)
UART_DLM  = UART+1         ; baud divisor, high           (DLAB = 1)
UART_LCR  = UART+3         ; line control, bit 7 = DLAB
UART_LSR  = UART+5         ; line status
LSR_DR    = $01            ;   a received byte is waiting
LSR_THRE  = $20            ;   transmitter holding register empty

CACHE     = $D500          ; cache registers
CACHE_CTRL = CACHE+0       ;   bit 0 enable; write bit 1: flush, bit 2: clear counters
CACHE_HITS = CACHE+1       ;   2 bytes; read the low byte first (it latches the high byte)
CACHE_MISS = CACHE+3       ;   2 bytes, the same

FB        = $A000          ; a 320x200 picture, 40 bytes a row (only its row table here)
FB_ROWS   = 200

; ---- variables -----------------------------------------------------------------
.zeropage
src:    .res 2             ; copy source / string pointer
dst:    .res 2             ; copy destination / framebuffer pointer
key:    .res 1             ; the received key
got:    .res 1             ; 1 once a key has arrived

.bss
rowlo:  .res FB_ROWS       ; address of each framebuffer row, low bytes
rowhi:  .res FB_ROWS       ; and high bytes

; ==== CODE: runs straight from flash, through the cache ======================
.segment "CODE"

.macro  print   str
        lda #<str
        sta src
        lda #>str
        sta src+1
        jsr puts
.endmacro

reset:  sei
        cld
        ldx #$FF
        txs
        jmp main

nmi:    rti

main:   lda #0
        sta got
        jsr uart_init
        print hello

        ; benchmark: the same routine three times
        lda #%100               ; cache off, counters cleared
        sta CACHE_CTRL
        jsr fb_rows
        lda #%111               ; cache on, flushed (cold), counters cleared
        sta CACHE_CTRL
        jsr fb_rows
        lda #%001               ; cache on, as it is (warm)
        sta CACHE_CTRL
        jsr fb_rows
        lda #%001               ; (end mark)
        sta CACHE_CTRL

        print hitmsg            ; "CACHE HITS $hhhh MISSES $hhhh"
        lda CACHE_HITS          ; low byte first: latches the high byte
        tax
        lda CACHE_HITS+1
        jsr puthex
        txa
        jsr puthex
        print missmsg
        lda CACHE_MISS
        tax
        lda CACHE_MISS+1
        jsr puthex
        txa
        jsr puthex
        print crlf

        lda #$01                ; interrupt when a byte arrives
        sta UART_IER
        cli
        print press
@wait:  lda got
        beq @wait
        print gotmsg
        lda key
        jsr putc
        print bye
halt:   jmp halt

; ---- UART ----------------------------------------------------------------------
uart_init:
        lda #$80                ; DLAB = 1: divisor registers
        sta UART_LCR
        lda #14                 ; divisor 14: 25.175 MHz / 16 / 14 = 112400 baud (115200 - 2.4 %)
        sta UART_DLL
        lda #0
        sta UART_DLM
        lda #$03                ; DLAB = 0, 8 data bits, no parity, 1 stop bit
        sta UART_LCR
        rts

putc:   pha                     ; send A: wait until the transmitter can take it
@wait:  lda UART_LSR
        and #LSR_THRE
        beq @wait
        pla
        sta UART_THR
        rts

puthex: pha                     ; send A as two hex digits
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @digit
        pla
        and #$0F
@digit: cmp #10                 ; 0-9 -> '0'-'9', 10-15 -> 'A'-'F'
        bcc @num
        adc #6                  ; carry is set: + 7
@num:   adc #'0'
        jmp putc

puts:   ldy #0                  ; send the 0-terminated string at (src)
@next:  lda (src),y
        beq @end
        jsr putc
        iny
        bne @next
@end:   rts

; IRQ: the UART has received a byte. Reading RBR clears the interrupt.
irq:    pha
        lda UART_RBR
        sta key
        lda #1
        sta got
        pla
        rti

; ---- framebuffer ---------------------------------------------------------------
fb_rows:                        ; rowlo/rowhi[y] = FB + y * 40
        lda #<FB
        sta dst
        lda #>FB
        sta dst+1
        ldx #0
@row:   lda dst
        sta rowlo,x
        lda dst+1
        sta rowhi,x
        clc
        lda dst
        adc #40
        sta dst
        bcc @same
        inc dst+1
@same:  inx
        cpx #FB_ROWS
        bne @row
        rts

; ---- text ----------------------------------------------------------------------
hello:  .byte "HELLO FROM THE 6502 ON AHB", 13, 10, 0
hitmsg: .byte "CACHE HITS $", 0
missmsg: .byte " MISSES $", 0
crlf:   .byte 13, 10, 0
press:  .byte "PRESS A KEY: ", 0
gotmsg: .byte 13, 10, "GOT ", 0
bye:    .byte 13, 10, "BYE", 13, 10, 0

; ==== vectors ===================================================================
.segment "VECTORS"
        .word nmi, reset, irq

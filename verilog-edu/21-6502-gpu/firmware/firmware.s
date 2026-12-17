; Firmware for the 6502 GPU SoC (ca65 assembler, cc65 toolchain).
;
; Runs from the SPI flash through the cache. It
;   - sets up the UART and prints a greeting,
;   - draws a picture of 132 lines (a border and four fans of "string art")
;     with the GPU, twice:
;       1. STREAMED: each line is sent as soon as it is computed, the GPU draws
;          while the CPU computes the next ones;
;       2. QUEUED: HOLD on, all 132 lines into the FIFO, HOLD off - the GPU
;          then draws with nothing holding it back but its own memory;
;     the second picture is the same as the first, so the screen doesn't change;
;   - prints BYE and stops. The testbench times both runs and checks the screen.
; The CPU never writes a pixel: it only sends coordinates.

; ---- hardware ----------------------------------------------------------------
UART      = $D200          ; 16550 registers
UART_THR  = UART+0         ; write: byte to send          (DLAB = 0)
UART_DLL  = UART+0         ; baud divisor, low            (DLAB = 1)
UART_DLM  = UART+1         ; baud divisor, high           (DLAB = 1)
UART_LCR  = UART+3         ; line control, bit 7 = DLAB
UART_LSR  = UART+5         ; line status
LSR_THRE  = $20            ;   transmitter holding register empty

GPU       = $D400          ; GPU registers
GPU_X0L   = GPU+0
GPU_X0H   = GPU+1
GPU_Y0    = GPU+2
GPU_X1L   = GPU+3
GPU_X1H   = GPU+4
GPU_Y1    = GPU+5          ;   writing Y1 sends the line
GPU_STAT  = GPU+6          ;   bit 0: FIFO full, bit 1: busy
GPU_CTRL  = GPU+7          ;   bit 0: HOLD
ST_FULL   = $01
ST_BUSY   = $02

CACHE_CTRL = $D500         ; cache: bit 0 enable, bit 1 flush

; ---- variables -----------------------------------------------------------------
.zeropage
src:    .res 2             ; string pointer
x0:     .res 2             ; the line to send
y0:     .res 1
x1:     .res 2
y1:     .res 1
a6:     .res 1             ; fans: i * 6, 0..186
b10:    .res 2             ; fans: i * 10, 0..310
n:      .res 1             ; fans: lines left

; ==== CODE: runs straight from flash, through the cache ======================
.segment "CODE"

.macro  print   str
        lda #<str
        sta src
        lda #>str
        sta src+1
        jsr puts
.endmacro

.macro  set16   var, value
        lda #<(value)
        sta var
        lda #>(value)
        sta var+1
.endmacro

reset:  sei
        cld
        ldx #$FF
        txs
        lda #%011               ; cache on, flushed
        sta CACHE_CTRL
        jsr uart_init
        print hello

        lda #0                  ; run 1: streamed (HOLD off; the write marks the start)
        sta GPU_CTRL
        jsr picture
        jsr gpu_wait
        print msg1

        lda #1                  ; run 2: queued - HOLD on, fill the FIFO
        sta GPU_CTRL
        jsr picture
        lda #0                  ; HOLD off: go
        sta GPU_CTRL
        jsr gpu_wait
        print msg2
        print bye
halt:   jmp halt

; ---- the GPU -------------------------------------------------------------------
line:                           ; send (x0,y0)-(x1,y1); waits while the FIFO is full
@full:  lda GPU_STAT
        and #ST_FULL
        bne @full
        lda x0
        sta GPU_X0L
        lda x0+1
        sta GPU_X0H
        lda y0
        sta GPU_Y0
        lda x1
        sta GPU_X1L
        lda x1+1
        sta GPU_X1H
        lda y1
        sta GPU_Y1              ; into the FIFO
        rts

gpu_wait:                       ; until every line is drawn
@busy:  lda GPU_STAT
        and #ST_BUSY
        bne @busy
        rts

; The picture: a border, then four fans of 32 lines, i = 0..31, a = 6i, b = 10i:
;   left -> bottom   (0, a)       - (b, 199)
;   bottom -> right  (b, 199)     - (319, 199 - a)
;   right -> top     (319, 199-a) - (319 - b, 0)
;   top -> left      (319 - b, 0) - (0, a)
picture:
        set16 x0, 0             ; border
        lda #0
        sta y0
        set16 x1, 319
        lda #0
        sta y1
        jsr line
        set16 x0, 319
        lda #199
        sta y1
        jsr line
        set16 x1, 0
        lda #199
        sta y0
        jsr line
        set16 x0, 0
        lda #0
        sta y1
        jsr line

        lda #0
        sta a6
        sta b10
        sta b10+1
        lda #32
        sta n
@fan:   set16 x0, 0             ; left -> bottom
        lda a6
        sta y0
        lda b10
        sta x1
        lda b10+1
        sta x1+1
        lda #199
        sta y1
        jsr line
        lda b10                 ; bottom -> right
        sta x0
        lda b10+1
        sta x0+1
        lda #199
        sta y0
        set16 x1, 319
        sec
        lda #199
        sbc a6
        sta y1
        jsr line
        set16 x0, 319           ; right -> top
        lda y1
        sta y0
        sec
        lda #<319
        sbc b10
        sta x1
        lda #>319
        sbc b10+1
        sta x1+1
        lda #0
        sta y1
        jsr line
        lda x1                  ; top -> left
        sta x0
        lda x1+1
        sta x0+1
        lda #0
        sta y0
        set16 x1, 0
        lda a6
        sta y1
        jsr line

        clc                     ; next: a += 6, b += 10
        lda a6
        adc #6
        sta a6
        clc
        lda b10
        adc #10
        sta b10
        bcc @nc
        inc b10+1
@nc:    dec n
        beq @done
        jmp @fan                ; (too far for a branch)
@done:  rts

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

puts:   ldy #0                  ; send the 0-terminated string at (src)
@next:  lda (src),y
        beq @end
        jsr putc
        iny
        bne @next
@end:   rts


; ---- text ----------------------------------------------------------------------
hello:  .byte "HELLO FROM THE 6502 GPU SOC", 13, 10, 0
msg1:   .byte "GPU: 132 LINES, STREAMED", 13, 10, 0
msg2:   .byte "GPU: 132 LINES, QUEUED", 13, 10, 0
bye:    .byte "BYE", 13, 10, 0

nmi:
irq:    rti

; ==== vectors ===================================================================
.segment "VECTORS"
        .word nmi, reset, irq

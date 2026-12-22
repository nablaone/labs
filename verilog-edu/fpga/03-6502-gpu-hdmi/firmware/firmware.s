; Firmware for the dual 6502 + GPU system with HDMI (ca65 assembler, cc65 toolchain).
;
; Both cores run this program from ROM; CID (A = core ID, see 17) tells them apart.
;   core 0  clears the screen, starts core 1, writes the text on the screen,
;           then answers the UART: every key comes back as "GOT x" and is
;           drawn on the monitor too
;   core 1  draws the lines (frame, two fans) and the points (a sine wave)
;
; Both send commands to the one GPU at the same time. A command takes several
; register writes, so each one is sent inside a spinlock: without it, one
; core's x0 would end up in the other core's line.

; ---- hardware ----------------------------------------------------------------
UART      = $D200          ; 16550 registers
UART_RBR  = UART+0         ; read: received byte          (DLAB = 0)
UART_THR  = UART+0         ; write: byte to send          (DLAB = 0)
UART_DLL  = UART+0         ; baud divisor, low            (DLAB = 1)
UART_IER  = UART+1         ; interrupt enable             (DLAB = 0)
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
GPU_Y1    = GPU+5          ;   y1, and draw the line
GPU_STAT  = GPU+6          ;   bit 0: FIFO full, bit 1: busy
GPU_CTRL  = GPU+7          ;   bit 0: HOLD
GPU_POINT = GPU+8          ;   y, and draw the point (x0, y)
GPU_CHAR  = GPU+9          ;   code, and draw it at (x0, y0); then x0 += 8
GPU_MODE  = GPU+10         ;   bit 0: characters clear their background
ST_FULL   = $01
ST_BUSY   = $02

SYS_CORES = $D600          ; bit 1: core 1 runs

.macro  cid                ; A = core ID, sets N and Z (opcode $02, new in 17)
        .byte $02
.endmacro

; ---- private variables: each core has its own zero page --------------------------
.zeropage
src:    .res 2             ; string pointer
x0:     .res 2             ; the line, point or text to send
y0:     .res 1
x1:     .res 2
y1:     .res 1
n:      .res 1             ; loop counter
b:      .res 1             ; fans: i * 8
khead:  .res 1             ; received keys: where the interrupt puts the next one
ktail:  .res 1             ;   and where the main program takes it
key:    .res 1
col:    .res 1             ; typing area: column 0..37
row:    .res 1             ;   and its y coordinate

; ---- shared memory ----------------------------------------------------------------
lock     = $0400           ; spinlock for the GPU: 1 = free, 0 = taken
done     = $0401           ; core 1 -> core 0: the drawing is sent
keys     = $0300           ; received keys, a ring of 256

COLS     = 38              ; typing area: 2 rows of 38 characters
ROW1     = 176
ROW2     = 186

.segment "CODE"

.macro  print   str        ; to the UART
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

.macro  line_   xa, ya, xb, yb
        set16 x0, xa
        lda #ya
        sta y0
        set16 x1, xb
        lda #yb
        sta y1
        jsr line
.endmacro

.macro  text_   xa, ya, str ; on the screen
        set16 x0, xa
        lda #ya
        sta y0
        set16 src, str
        jsr gputs
.endmacro

reset:  sei
        cld
        ldx #$FF                ; each core: its own stack
        txs
        cid
        beq core0
        jmp core1

; ==== core 0: text and the UART ====================================================
core0:  lda #0
        sta khead
        sta ktail
        sta done
        lda #1
        sta lock
        jsr uart_init
        print hello
        jsr clear               ; S1 resets the CPUs, not the picture: wipe the old one
        lda #%10                ; let core 1 go
        sta SYS_CORES

        text_ 116, 8, t_title   ; (320 - 11 * 8) / 2
        text_ 52, 24, t_sub
        text_ 8, 164, t_type

@wait:  lda done                ; until core 1 has sent everything
        beq @wait
        jsr gpu_wait            ;   and it is on the screen
        print drawn

        lda #ROW1
        sta row
        lda #0
        sta col
        lda #$01                ; interrupt when a byte arrives
        sta UART_IER
        cli

ask:    print press
@wait:  lda ktail
        cmp khead
        beq @wait
        tax
        lda keys,x
        sta key
        inc ktail
        print gotmsg
        lda key
        jsr putc
        print crlf
        jsr show_key
        jmp ask

; draw the key in the typing area; Enter or a full row goes to the other row
show_key:
        lda key
        cmp #13
        beq newrow
        cmp #32                 ; not printable: nothing to draw
        bcc @done
        cmp #127
        bcs @done
        lda col
        cmp #COLS
        bne @fits
        jsr newrow
@fits:  lda #0                  ; x0 = 8 + col * 8, up to 304
        sta x0+1
        ldx col
        inx
        txa
        asl a
        asl a
        asl a
        rol x0+1
        sta x0
        jsr take
        lda x0
        sta GPU_X0L
        lda x0+1
        sta GPU_X0H
        lda row
        sta GPU_Y0
        jsr room
        lda key
        sta GPU_CHAR
        jsr give
        inc col
@done:  rts

newrow: lda row                 ; the other row, wiped
        eor #ROW1 ^ ROW2
        sta row
        lda #0
        sta col
        jsr take
        lda #8
        sta GPU_X0L
        lda #0
        sta GPU_X0H
        lda row
        sta GPU_Y0
        ldx #COLS
        jsr spaces
        jmp give

; ==== core 1: lines and points =======================================================
core1:  line_ 0, 0, 319, 0      ; the frame
        line_ 319, 0, 319, 199
        line_ 319, 199, 0, 199
        line_ 0, 199, 0, 0
        line_ 0, 34, 319, 34    ; under the title
        line_ 0, 159, 319, 159  ; above the typing area

        ; two fans of 20 lines, i = 0..19, mirror images:
        ;   (8, 36 + 6i) - (8 + 8i, 155)   and   (311, 36 + 6i) - (311 - 8i, 155)
        lda #36
        sta y0
        lda #155
        sta y1
        lda #0
        sta b
        lda #20
        sta n
@fan:   set16 x0, 8
        clc
        lda b
        adc #8
        sta x1
        lda #0
        sta x1+1
        jsr line
        set16 x0, 311
        sec
        lda #<311
        sbc b
        sta x1
        lda #>311
        sbc #0
        sta x1+1
        jsr line
        clc
        lda b
        adc #8
        sta b
        lda y0
        adc #6                  ; (b <= 160: carry is clear)
        sta y0
        dec n
        bne @fan

        set16 x0, 64            ; three periods of a sine, point by point: x = 64..255
@sine:  lda x0
        and #63
        tax
        lda sine,x
        sta y0
        jsr point
        inc x0
        bne @sine

        lda #1
        sta done
halt:   jmp halt

; ==== the GPU =========================================================================
take:   lsr lock                ; atomic test-and-clear (17): carry = it was free
        bcc take
        rts
give:   pha
        lda #1
        sta lock
        pla
        rts

room:   lda GPU_STAT            ; wait until the FIFO can take a command
        and #ST_FULL
        bne room
        rts

gpu_wait:                       ; until everything sent is on the screen
        lda GPU_STAT
        and #ST_BUSY
        bne gpu_wait
        rts

line:   jsr take                ; (x0,y0)-(x1,y1)
        jsr room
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
        sta GPU_Y1              ; send
        jmp give

point:  jsr take                ; (x0,y0)
        jsr room
        lda x0
        sta GPU_X0L
        lda x0+1
        sta GPU_X0H
        lda y0
        sta GPU_POINT           ; send
        jmp give

gputs:  jsr take                ; the 0-terminated string at (src), at (x0,y0)
        lda x0
        sta GPU_X0L
        lda x0+1
        sta GPU_X0H
        lda y0
        sta GPU_Y0
        ldy #0
@next:  jsr room
        lda (src),y
        beq @end
        sta GPU_CHAR            ; send; the GPU moves x0 to the next cell
        iny
        bne @next
@end:   jmp give

spaces: jsr room                ; X spaces at the GPU's current position
        lda #' '
        sta GPU_CHAR
        dex
        bne spaces
        rts

clear:  lda #1                  ; 25 rows of 40 opaque spaces wipe the screen
        sta GPU_MODE            ; (opaque from here on)
        lda #0
        sta y0
@row:   lda #0
        sta GPU_X0L
        sta GPU_X0H
        lda y0
        sta GPU_Y0
        ldx #40
        jsr spaces
        clc
        lda y0
        adc #8
        sta y0
        cmp #200
        bne @row
        jmp gpu_wait            ; before anything is drawn over it

; ==== the UART ========================================================================
uart_init:
        lda #$80                ; DLAB = 1: divisor registers
        sta UART_LCR
        lda #14                 ; divisor 14: 25.2 MHz / 16 / 14 = 112500 baud (115200 - 2.3 %)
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

irq:    pha                     ; a byte arrived (core 0 only); reading it clears the interrupt
        txa
        pha
        ldx khead
        lda UART_RBR
        sta keys,x
        inc khead
        pla
        tax
        pla
nmi:    rti

; ---- data ------------------------------------------------------------------------------
hello:   .byte "HELLO WORLD FROM THE DUAL 6502 GPU SOC", 13, 10, 0
drawn:   .byte "CORE 0 DREW THE TEXT, CORE 1 THE LINES AND POINTS", 13, 10, 0
press:   .byte "PRESS A KEY: ", 0
gotmsg:  .byte 13, 10, "GOT ", 0
crlf:    .byte 13, 10, 0

t_title: .byte "HELLO WORLD", 0
t_sub:   .byte "Dual 6502 + GPU on Wishbone", 0
t_type:  .byte "Type on the UART:", 0

sine:                           ; 84 - 28 sin(2 pi i / 64)
        .byte 84, 81, 79, 76, 73, 71, 68, 66, 64, 62, 61, 59, 58, 57, 57, 56
        .byte 56, 56, 57, 57, 58, 59, 61, 62, 64, 66, 68, 71, 73, 76, 79, 81
        .byte 84, 87, 89, 92, 95, 97, 100, 102, 104, 106, 107, 109, 110, 111, 111, 112
        .byte 112, 112, 111, 111, 110, 109, 107, 106, 104, 102, 100, 97, 95, 92, 89, 87

; ==== vectors ===================================================================
.segment "VECTORS"
        .word nmi, reset, irq

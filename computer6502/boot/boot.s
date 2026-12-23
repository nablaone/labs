; The boot ROM ($F800-$FFFF). After every reset core 0 comes here:
;
;   1. a program on the SD card: load it;
;   2. none there, but one still in RAM (it survives a reset): take that;
;   3. neither: wait for a loader on the UART.
;
; Before starting a program it listens on the UART for half a second, so a loader
; always gets in.
;
; THE TEXT ON THE SCREEN stays there: the program finds it at $0100, ending with a 0
; byte, and can go on below it.
;
; PROGRAM IMAGE, loaded at $0200 (made by tools/image.py):
;   $0200  "C65", 1      magic
;   $0204  end           address after the last byte
;   $0206  crc           CRC-16 of $0208 .. end-1
;   $0208  start of core 0
;   $020A  start of core 1
;   $020C  interrupt handler
; The image must not change itself, or it can't be started again after a reset.
;
; ON THE SD CARD: a partition of type $7F in the ordinary partition table (sector 0,
; MBR). The image is in its first sectors.
;
; UART PROTOCOL, 115200 baud (tools/load.py). The loader sends frames:
;   $A5 $5A  type  addr(2)  len  [data]  crc(2)      low bytes first
; and the ROM answers each with ACK ($06) or NAK ($15).
;   'P'  ping: stay in the boot ROM           (no data)
;   'W'  write len bytes (0 = 256) to addr: only $0200-$EFFF
;   'G'  check the image and start it         (no data)
; The crc covers type to data. CRC-16: polynomial $1021, start $FFFF.

UART_DATA = $F000
UART_IER  = $F001
UART_DLM  = $F001
UART_LCR  = $F003
UART_LSR  = $F005
GPU_X0L   = $F100
GPU_X0H   = $F101
GPU_Y0    = $F102
GPU_STAT  = $F106
GPU_CTRL  = $F107
GPU_CHAR  = $F109
GPU_MODE  = $F10A

IMAGE     = $0200
IMG_END   = IMAGE+4
IMG_CRC   = IMAGE+6
IMG_BODY  = IMAGE+8
IMG_CORE0 = IMAGE+8
IMG_CORE1 = IMAGE+10
IMG_IRQ   = IMAGE+12

MBR       = $EE00               ; sector 0 goes to the end of RAM: a program in RAM survives
LOG       = $0100               ; the text so far, at most 127 characters
MBR_TABLE = MBR+$1BE            ; 4 entries of 16 bytes: type at 4, first sector at 8
MBR_SIGN  = MBR+$1FE            ; $55 $AA
BOOT_TYPE = $7F

        .import _sd_init, _sd_read, _sd_lba
        .exportzp ptr1, tmp1, tmp2

ACK = $06
NAK = $15
WINDOW = 4                      ; getc timeouts (about 0.1 s each) before starting

        .zeropage
crc:    .res 2
ptr:    .res 2
len:    .res 1
type:   .res 1
bad:    .res 1                  ; nonzero: don't write, answer NAK
idx:    .res 1
wait:   .res 2                  ; getc's timeout counter
left:   .res 1                  ; timeouts until the image starts; 0 = never
ypos:   .res 1                  ; screen row, pixels
str:    .res 2
logged: .res 1                  ; characters in LOG
secs:   .res 1                  ; sectors read: a dot after every 4th, 2 KB
ptr1:   .res 2                  ; sd.s works with these
tmp1:   .res 1
tmp2:   .res 1

.macro  print   s
        lda     #<s
        ldx     #>s
        jsr     puts
.endmacro

        .code
reset:  sei
        cld
        ldx     #$FF
        txs
        .byte   $02             ; CID: A = core number
        beq     core0
        jmp     (IMG_CORE1)     ; core 1: the program has released it

core0:  lda     #$83            ; 8N1, divisor 14: 112500 baud
        sta     UART_LCR
        lda     #14
        sta     UART_DATA
        lda     #0
        sta     UART_DLM
        lda     #$03
        sta     UART_LCR
        jsr     clear
        lda     #0
        sta     logged
        sta     left
        print   hello
        jsr     card
        bcc     ready
        jsr     check
        bcs     nothing
        print   inram
ready:
        lda     #WINDOW
        sta     left
        bne     frame           ; always
nothing:
        print   none

; ---- wait for a frame ---------------------------------------------------------------
frame:  ldx     #$FF            ; errors arrive here from inside subroutines
        txs
        jsr     getc
        bcc     @byte
        lda     left            ; nothing came for a while
        beq     frame
        dec     left
        bne     frame
        jmp     start
@byte:  cmp     #$A5
        bne     frame
        jsr     getc
        bcs     frame
        cmp     #$5A
        bne     frame

        ldx     #$FF
        stx     crc
        stx     crc+1
        inx
        stx     bad
        jsr     getcrc
        sta     type
        jsr     getcrc
        sta     ptr
        jsr     getcrc
        sta     ptr+1
        jsr     getcrc
        sta     len
        lda     type
        cmp     #'W'
        bne     tail

        ; is all of addr .. addr+len-1 inside $0200-$EFFF?
        lda     ptr+1
        cmp     #>IMAGE
        bcc     @bad
        ldx     len
        dex                     ; len-1; 0 becomes 255
        txa
        clc
        adc     ptr
        lda     ptr+1
        adc     #0
        bcs     @bad
        cmp     #$F0
        bcc     @data
@bad:   inc     bad
@data:  lda     #0
        sta     idx
@next:  jsr     getcrc
        ldy     bad
        bne     @skip
        ldy     idx
        sta     (ptr),y
@skip:  inc     idx
        lda     idx
        cmp     len
        bne     @next

tail:   jsr     getc            ; the frame's own crc
        bcs     nak
        cmp     crc
        beq     :+
        inc     bad
:       jsr     getc
        bcs     nak
        cmp     crc+1
        bne     nak
        lda     bad
        bne     nak

        lda     #0              ; a loader is here: don't start by yourself
        sta     left
        lda     type
        cmp     #'G'
        beq     go
        cmp     #'W'
        beq     ack
        cmp     #'P'
        bne     nak
ack:    lda     #ACK
        jsr     uputc
        jmp     frame
nak:    lda     #NAK
        jsr     uputc
        jmp     frame

go:     jsr     check
        bcs     nak
        lda     #ACK
        jsr     uputc
start:  print   starting
        jmp     (IMG_CORE0)

; ---- load the image from the SD card. C = 0: there is a valid one now ---------------------
card:   print   sdcard
        jsr     _sd_init
        bne     @nocard
        ldx     #3              ; A = 0
:       sta     _sd_lba,x
        dex
        bpl     :-
        lda     #<MBR
        ldx     #>MBR
        jsr     _sd_read
        bne     @error
        lda     MBR_SIGN
        cmp     #$55
        bne     @nopart
        lda     MBR_SIGN+1
        cmp     #$AA
        bne     @nopart
        ldx     #0
@entry: lda     MBR_TABLE+4,x
        cmp     #BOOT_TYPE
        beq     @found
        txa
        clc
        adc     #16
        tax
        cmp     #64
        bne     @entry
@nopart: print  nopart
        sec
        rts
@nocard: print  nocard
        sec
        rts
@error: print   sderror
        sec
        rts

@found: ldy     #0
:       lda     MBR_TABLE+8,x
        sta     _sd_lba,y
        inx
        iny
        cpy     #4
        bne     :-
        lda     #<IMAGE         ; the first sector says how long the image is
        ldx     #>IMAGE
        jsr     _sd_read
        bne     @error
        jsr     header
        bcs     @bad
        lda     #1
        sta     secs
@more:  lda     ptr1            ; ptr1 >= end?
        cmp     IMG_END
        lda     ptr1+1
        sbc     IMG_END+1
        bcs     @all
        ldx     #0
:       inc     _sd_lba,x
        bne     :+
        inx
        cpx     #4
        bne     :-
:       lda     ptr1            ; sd_read leaves it behind the last sector
        ldx     ptr1+1
        jsr     _sd_read
        bne     @late
        inc     secs
        lda     secs
        and     #3
        bne     @more
        print   dot
        jmp     @more
@late:  print   crlf            ; the dots have a line of their own
        jmp     @error
@all:   print   crlf
        jsr     check
        bcs     @bad
        print   loaded
        clc
        rts
@bad:   print   badprog
        sec
        rts

; ---- is there a valid image? C = 0: yes ------------------------------------------------
check:  jsr     header
        bcc     sum
        rts

header: ldx     #3              ; only the first bytes: the name and a possible length
@magic: lda     IMAGE,x
        cmp     magic,x
        bne     @no
        dex
        bpl     @magic
        lda     IMG_END+1       ; IMG_BODY < end <= $F000
        cmp     #>IMAGE
        bcc     @no
        bne     :+
        lda     IMG_END
        cmp     #<IMG_BODY+1
        bcc     @no
:       lda     IMG_END+1
        cmp     #$F0
        bcc     @yes
        bne     @no
        lda     IMG_END
        bne     @no
@yes:   clc
        rts
@no:    sec
        rts

sum:    lda     #$FF
        sta     crc
        sta     crc+1
        lda     #<IMG_BODY
        sta     ptr
        lda     #>IMG_BODY
        sta     ptr+1
@byte:  ldy     #0
        lda     (ptr),y
        jsr     crcadd
        inc     ptr
        bne     :+
        inc     ptr+1
:       lda     ptr
        cmp     IMG_END
        bne     @byte
        lda     ptr+1
        cmp     IMG_END+1
        bne     @byte
        lda     crc
        cmp     IMG_CRC
        bne     @no
        lda     crc+1
        cmp     IMG_CRC+1
        bne     @no
        clc
        rts
@no:    sec
        rts

; ---- CRC-16 without a table (Greg Cook's method): adds A. Changes X, Y ---------------------
crcadd: eor     crc+1
        sta     crc+1
        lsr
        lsr
        lsr
        lsr
        tax
        asl
        eor     crc
        sta     crc
        txa
        eor     crc+1
        sta     crc+1
        asl
        asl
        asl
        tax
        asl
        asl
        eor     crc+1
        tay
        txa
        rol
        eor     crc
        sta     crc+1
        sty     crc
        rts

; ---- the UART ---------------------------------------------------------------------------
getc:   lda     #0              ; C = 1: nothing came for about 0.1 s
        sta     wait
        sta     wait+1
@poll:  lda     UART_LSR
        and     #$01
        bne     @got
        inc     wait
        bne     @poll
        inc     wait+1
        bne     @poll
        sec
        rts
@got:   lda     UART_DATA
        clc
        rts

getcrc: jsr     getc            ; a byte of a frame; if it doesn't come, give up the frame
        bcs     @lost
        pha
        jsr     crcadd
        pla
        rts
@lost:  jmp     nak

uputc:  pha
:       lda     UART_LSR
        and     #$20
        beq     :-
        pla
        sta     UART_DATA
        rts

; ---- text, on the UART and the screen -------------------------------------------------------
puts:   sta     str
        stx     str+1
        ldy     #0
@next:  lda     (str),y
        beq     @done
        iny
        jsr     uputc
        ldx     logged
        bmi     :+
        sta     LOG,x
        inc     logged
        pha
        lda     #0
        sta     LOG+1,x
        pla
:       cmp     #10
        beq     @line
        cmp     #13
        beq     @next
        sta     GPU_CHAR        ; x0 moves on by itself
        bne     @next
@line:  lda     ypos
        clc
        adc     #8
        sta     ypos
        jsr     line
        jmp     @next
@done:  rts

line:   lda     #0              ; the GPU to the start of row ypos
        sta     GPU_X0L
        sta     GPU_X0H
        lda     ypos
        sta     GPU_Y0
        rts

clear:  lda     #1              ; characters replace what was there
        sta     GPU_MODE
        lda     #0
        sta     ypos
@row:   jsr     line
:       lda     GPU_STAT        ; a row fits into the empty FIFO
        and     #$02
        bne     :-
        lda     #' '
        ldx     #40
:       sta     GPU_CHAR
        dex
        bne     :-
        lda     ypos
        clc
        adc     #8
        sta     ypos
        cmp     #200
        bne     @row
        lda     #0
        sta     ypos
        jmp     line

irq:    jmp     (IMG_IRQ)
nmi:    rti                     ; not connected

magic:    .byte "C65", 1
hello:    .byte 13, 10, "6502 boot ROM", 13, 10, 0
none:     .byte "Waiting for the UART", 13, 10, 0
sdcard:   .byte "SD card: ", 0
nocard:   .byte "none", 13, 10, 0
nopart:   .byte "no boot partition", 13, 10, 0
sderror:  .byte "read error", 13, 10, 0
badprog:  .byte "no valid program", 13, 10, 0
loaded:   .byte "Program loaded"           ; and:
crlf:     .byte 13, 10, 0
dot:      .byte ".", 0
inram:    .byte "Program still in RAM", 13, 10, 0
starting: .byte "Starting", 13, 10, 0

        .segment "VECTORS"
        .word   nmi, reset, irq

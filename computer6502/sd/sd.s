; SD card driver, SPI mode: whole sectors of 512 bytes. The boot ROM and the
; firmware both use it; the firmware also gets sd_write (WITH_WRITE).
;
; Works in ptr1, tmp1 and tmp2: cc65's zero-page variables, which FreeRTOS saves
; with each task. The boot ROM has its own with the same names. Not reentrant:
; one task at a time.
;
;   uint8_t sd_init( void )                        all return 0 = good, 1 = failed
;   uint8_t __fastcall__ sd_read( void * buf )     sector sd_lba -> buf
;   uint8_t __fastcall__ sd_write( const void * buf )
;
; Old cards (up to 2 GB, SDSC) count addresses in bytes, newer ones in sectors:
; sd_init finds out which.

        .export _sd_init, _sd_read, _sd_lba
        .importzp ptr1, tmp1, tmp2

SPI_DATA = $F500
SPI_CTRL = $F501
SELECT   = $01
FAST     = $02
TOKEN    = $FE                  ; starts a data block

        .bss
_sd_lba: .res 4                 ; low byte first
arg:     .res 4                 ; the command's argument, low byte first
sectors: .res 1                 ; nonzero: the card counts in sectors

        .code
; Send A (or $FF), return the byte received. Flags N and Z are set by it.
spi_ff: lda     #$FF
spi:    sta     SPI_DATA
:       bit     SPI_CTRL
        bmi     :-
        lda     SPI_DATA
        rts

; Command A with `arg`. Returns the card's answer R1 (Z = 1: 0, all is well), or a
; value >= $80: no answer. Keeps X.
command:
        pha
        jsr     spi_ff          ; the card may need 8 clocks after the last one
        pla
        pha
        ora     #$40
        jsr     spi
        ldy     #3
@arg:   lda     arg,y
        jsr     spi
        dey
        bpl     @arg
        pla                     ; only commands 0 and 8 need a correct CRC
        cmp     #8
        beq     @eight
        lda     #$95
        bne     @crc
@eight: lda     #$87
@crc:   jsr     spi
        ldy     #10
@wait:  jsr     spi_ff
        bpl     @done
        dey
        bne     @wait
@done:  ora     #0              ; flags of A
        rts

clear_arg:
        lda     #0
        sta     arg
        sta     arg+1
        sta     arg+2
        sta     arg+3
        rts

_sd_init:
        lda     #0              ; not selected, slow
        sta     SPI_CTRL
        ldx     #10             ; at least 74 clocks to wake up
:       jsr     spi_ff
        dex
        bne     :-
        lda     #SELECT
        sta     SPI_CTRL
        ldx     #20
@reset: jsr     clear_arg
        lda     #0              ; CMD0: reset, SPI mode
        jsr     command
        cmp     #1              ; 1 = idle
        beq     @idle
        dex
        bne     @reset
        jmp     failed          ; no card

@idle:  lda     #$AA            ; CMD8: "I know cards of version 2". Older ones say
        sta     arg             ; "illegal command", which is fine
        lda     #1
        sta     arg+1
        lda     #8
        jsr     command
        cmp     #1
        bne     @start
        jsr     skip4
@start: jsr     clear_arg
        sta     tmp1            ; up to 4096 times: 1.5 seconds
        lda     #16
        sta     tmp2
        lda     #$40            ; "I know cards that count in sectors"
        sta     arg+3
@again: lda     #55             ; CMD55 + CMD41: start up. 1 = still busy
        jsr     command
        lda     #41
        jsr     command
        beq     @ready
        cmp     #1
        bne     failed
        dec     tmp1
        bne     @again
        dec     tmp2
        bne     @again
        beq     failed          ; always

@ready: lda     #58             ; CMD58: does it count in sectors?
        jsr     command
        bne     failed
        jsr     spi_ff
        and     #$40
        sta     sectors
        ldx     #3
        jsr     skip
        jsr     clear_arg       ; CMD16: 512 bytes a sector
        lda     #2
        sta     arg+1
        lda     #16
        jsr     command
        bne     failed

good:   lda     #0
        beq     finish          ; always
failed: lda     #1
finish: pha
        lda     #FAST           ; not selected; 8 clocks to let go of the wire
        sta     SPI_CTRL
        jsr     spi_ff
        pla
        ldx     #0
        cmp     #0              ; Z = 1: good
        rts

skip4:  ldx     #4
skip:   jsr     spi_ff
        dex
        bne     skip
        rts

; Select the card and send command A for sector sd_lba
at_sector:
        pha
        lda     #SELECT | FAST
        sta     SPI_CTRL
        ldx     #3
:       lda     _sd_lba,x
        sta     arg,x
        dex
        bpl     :-
        lda     sectors
        bne     @go
        lda     arg+2           ; in bytes: times 512
        sta     arg+3
        lda     arg+1
        sta     arg+2
        lda     arg
        asl     a
        sta     arg+1
        rol     arg+2
        rol     arg+3
        lda     #0
        sta     arg
@go:    sta     tmp1            ; a timeout counter for what follows. (Its start value
        lda     #0              ; doesn't matter, tmp2 does)
        sta     tmp2
        pla
        jmp     command

; Next byte, C = 1: 65536 of them have passed
next:   jsr     spi_ff
        inc     tmp1
        bne     :+
        inc     tmp2
        bne     :+
        sec
        rts
:       clc
        rts

; Leaves ptr1 behind the sector
_sd_read:
        sta     ptr1
        stx     ptr1+1
        lda     #17             ; CMD17: read a sector
        jsr     at_sector
        bne     failed
@wait:  jsr     next
        bcs     failed
        cmp     #$FF
        beq     @wait
        cmp     #TOKEN          ; or an error
        bne     failed
        ldx     #2
        ldy     #0
@byte:  jsr     spi_ff
        sta     (ptr1),y
        iny
        bne     @byte
        inc     ptr1+1
        dex
        bne     @byte
        jsr     spi_ff          ; CRC: not checked, a program has its own
        jsr     spi_ff
        jmp     good

.ifdef WITH_WRITE
        .export _sd_write
_sd_write:
        sta     ptr1
        stx     ptr1+1
        lda     #24             ; CMD24: write a sector
        jsr     at_sector
        bne     @bad
        jsr     spi_ff
        lda     #TOKEN
        jsr     spi
        ldx     #2
        ldy     #0
@byte:  lda     (ptr1),y
        jsr     spi
        iny
        bne     @byte
        inc     ptr1+1
        dex
        bne     @byte
        jsr     spi_ff          ; CRC: the card doesn't look
        jsr     spi_ff
        jsr     spi_ff
        and     #$1F
        cmp     #$05            ; accepted
        bne     @bad
@busy:  jsr     next            ; 0 while it writes
        bcs     @bad
        cmp     #$FF
        bne     @busy
        jmp     good
@bad:   jmp     failed
.endif

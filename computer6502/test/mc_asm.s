; The parts of the multicore test that must be exact instructions.
        .export _race, _locked, _inc_n, _dec_n, _incx_n, _decx_n, _private, _work
        .export _fill, _verify, _hammer, _wai, _wai_masked, _take, _skew, _vPortIRQ
        .import _smp_take, _smp_give
        .export _counter, _byte, _buf, _bells, _ticks, _uarts

INT_ACTIVE = $F402
INT_ANSWER = $F405
TIM_ACK    = $F204
UART_IER   = $F001

.macro  cid
        .byte   $02
.endmacro

        .bss
_counter: .res 3
_byte:    .res 1
_buf:     .res 256
_bells:   .res 2                ; per core, counted by the interrupt handler
_ticks:   .res 2
_uarts:   .res 2
hits:     .res 1

        .zeropage
n:      .res 1
seed:   .res 1
err:    .res 1
ptr:    .res 2

        .code
; void __fastcall__ race( uint8_t n ): counter += n, 16 bits, with no lock
_race:  sta     n
@loop:  clc
        lda     _counter
        adc     #1
        sta     _counter
        lda     _counter+1
        adc     #0
        sta     _counter+1
        dec     n
        bne     @loop
        rts

; void __fastcall__ locked( uint8_t n ): counter += n, 24 bits, inside lock 0
_locked:
        sta     n
@loop:  php
        sei
        lda     #0
        jsr     _smp_take
        clc
        lda     _counter
        adc     #1
        sta     _counter
        lda     _counter+1
        adc     #0
        sta     _counter+1
        lda     _counter+2
        adc     #0
        sta     _counter+2
        lda     #0
        jsr     _smp_give
        plp
        dec     n
        bne     @loop
        rts

; One atomic instruction, n times
_inc_n: tax
:       inc     _byte
        dex
        bne     :-
        rts
_dec_n: tax
:       dec     _byte
        dex
        bne     :-
        rts
_incx_n:
        sta     n
        ldx     #$FF            ; indexed, usually across a page boundary
:       inc     _byte-$FF,x
        dec     n
        bne     :-
        rts
_decx_n:
        sta     n
        ldx     #$FF
:       dec     _byte-$FF,x
        dec     n
        bne     :-
        rts

; uint8_t __fastcall__ private( uint8_t seed ): fill this core's own zero page
; ($80-$FF) and stack ($0110-$018F), read back, return the number of errors
_private:
        sta     seed
        lda     #0
        sta     err
        ldx     #$7F
@fill:  txa
        eor     seed
        sta     $80,x
        eor     #$FF
        sta     $0110,x
        dex
        bpl     @fill
        ldx     #$7F
@check: txa
        eor     seed
        cmp     $80,x
        beq     :+
        inc     err
:       eor     #$FF
        cmp     $0110,x
        beq     :+
        inc     err
:       dex
        bpl     @check
        lda     err
        ldx     #0
        rts

; void __fastcall__ fill( uint8_t seed ) / uint8_t __fastcall__ verify( uint8_t seed )
_fill:  sta     seed
        ldy     #0
:       tya
        eor     seed
        sta     _buf,y
        iny
        bne     :-
        rts
_verify:
        sta     seed
        lda     #0
        sta     err
        tay
:       tya
        eor     seed
        cmp     _buf,y
        beq     @ok
        inc     err
@ok:    iny
        bne     :-
        lda     err
        ldx     #0
        rts

; void work( void ): a fixed amount of work in shared RAM, to measure its time
_work:  ldy     #100
@outer: ldx     #0
@inner: lda     _buf,x
        inx
        bne     @inner
        dey
        bne     @outer
        rts

; void hammer( void ): bus traffic of every kind, forever
_hammer:
        inc     hits
        lda     hits
        sta     hits
        asl     hits
        ldx     hits
        lda     _buf,x
        jsr     @sub
        jmp     _hammer
@sub:   rts

; void wai( void ), interrupts on. void wai_masked( void ): only wakes up
_wai:   .byte   $CB
        rts
_wai_masked:
        php
        sei
        .byte   $CB
        plp
        rts

; uint8_t take( void ): TAKE byte, once. 1 = got it, 0 = an interrupt ended the wait
_take:  .byte   $03
        .word   _byte
        lda     #0
        tax
        rol     a
        rts

; void __fastcall__ skew( uint8_t n ): a delay in steps of one NOP, n = 0..40
_skew:  sta     n
        sec
        lda     #<@end
        sbc     n
        sta     ptr
        lda     #>@end
        sbc     #0
        sta     ptr+1
        jmp     (ptr)
        .res    40, $EA
@end:   rts

; The interrupt handler, for both cores: count, and quiet the source.
; It uses only the registers and per-core counters.
_vPortIRQ:
        pha
        txa
        pha
        tya
        pha
        cid
        tax
        lda     INT_ACTIVE,x
        tay                     ; keep it
        and     #$04
        beq     @timer
        txa                     ; bit of core 0: 1, core 1: 2
        clc
        adc     #1
        sta     INT_ANSWER
        inc     _bells,x
@timer: tya
        and     #$02
        beq     @uart
        sta     TIM_ACK
        inc     _ticks,x
@uart:  tya
        and     #$01
        beq     @done
        lda     #0
        sta     UART_IER
        inc     _uarts,x
@done:  pla
        tay
        pla
        tax
        pla
        rti

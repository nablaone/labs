; Memory test for the SDRAM: fills RAM from $0600 to $EFFF with pseudo-random bytes, waits,
; and compares. The first round waits 60 seconds: without refresh the data would be gone.
; Then short rounds, each with other data. Runs on core 0, without FreeRTOS. Anything on the
; UART resets the computer, so that a loader can get in. (make ramtest)

UART    = $F000
STATUS  = $F005
COUNT0  = $F208                 ; 100 us counter; reading the low byte holds the others
COUNT1  = $F209
RESET   = $F302
FIRST   = $06

        .import __IMG_LAST__
        .zeropage
p:      .res 2
rnd:    .res 2
seed:   .res 2
bad:    .res 2
secs:   .res 1
last:   .res 1
units:  .res 1
rounds: .res 1

        .segment "HEADER"               ; see boot/boot.s
        .byte   "C65", 1
        .word   __IMG_LAST__, 0, start, start, irq

        .macro  print s
        ldx     #<s
        ldy     #>s
        jsr     puts
        .endmacro

        .code
irq:    rti
start:  sei
        ldx     #$FF
        txs
        lda     #$5A
        sta     seed
        lda     #$C3
        sta     seed+1
        print   hello
        lda     #60
        sta     secs
round:  jsr     begin
@fill:  jsr     random
        sta     (p),y
        iny
        bne     @fill
        inc     p+1
        lda     p+1
        cmp     #$F0
        bne     @fill

        lda     secs            ; wait
        beq     @check
@sec:   lda     #40             ; 40 x 25.6 ms: about a second
        sta     units
@unit:  jsr     listen
        lda     COUNT0
        lda     COUNT1
        cmp     last
        beq     @unit
        sta     last
        dec     units
        bne     @unit
        lda     #'.'
        jsr     putc
        dec     secs
        bne     @sec
        jsr     crlf

@check: jsr     begin
        sty     bad
        sty     bad+1
@next:  jsr     random
        cmp     (p),y
        beq     @same
        inc     bad
        bne     @same
        inc     bad+1
@same:  iny
        bne     @next
        inc     p+1
        lda     p+1
        cmp     #$F0
        bne     @next

        lda     bad
        ora     bad+1
        bne     @fail
        print   pass
        jsr     listen
        inc     seed            ; the next round: other data
        inc     seed
        inc     rounds
        jmp     round
@fail:  print   fail
        lda     bad+1
        jsr     hex
        lda     bad
        jsr     hex
        jsr     crlf
@stop:  jsr     listen
        jmp     @stop

listen: lda     STATUS
        and     #1
        beq     :+
        lda     #$A5
        sta     RESET
:       rts

begin:  ldy     #0
        sty     p
        lda     #FIRST
        sta     p+1
        lda     seed
        sta     rnd
        lda     seed+1
        sta     rnd+1
        rts

; 16-bit Galois LFSR, 8 steps would be slow: 1 step, and the two bytes mixed
random: lda     rnd+1
        lsr     a
        sta     rnd+1
        ror     rnd
        bcc     :+
        eor     #$B4
        sta     rnd+1
:       lda     rnd
        eor     rnd+1
        eor     p+1
        rts

hex:    pha
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        jsr     @one
        pla
        and     #15
@one:   cmp     #10
        bcc     :+
        adc     #6
:       adc     #'0'
putc:   pha
:       lda     STATUS
        and     #$20
        beq     :-
        pla
        sta     UART
        rts
crlf:   lda     #13
        jsr     putc
        lda     #10
        bne     putc
puts:   stx     p
        sty     p+1
        ldy     #0
@next:  lda     (p),y
        beq     @done
        jsr     putc
        iny
        bne     @next
@done:  rts

hello:  .byte   13, 10, "RAM test: $0600-$EFFF, first 60 seconds of waiting", 13, 10, 0
pass:   .byte   "PASS", 13, 10, 0
fail:   .byte   "FAIL: wrong bytes: $", 0

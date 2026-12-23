; Locks between the two cores, for the FreeRTOS port. Tested by test/mc.c.
;
; FreeRTOS needs two of them, and the same core may take one again while it holds
; it (they are recursive). Call them with interrupts masked (sei): an interrupt
; handler that wants a lock its own core is just taking would wait forever.
;
; The one atomic step is TAKE, this CPU's own instruction: carry = 1 if the lock
; was free (1) and is now ours (0). If it is taken, the core sleeps off the bus
; until the owner writes to it. On another 6502, LSR in a loop does the same job.

        .export _smp_init, _smp_take, _smp_give, _smp_core
        .export _smp_owner

NOBODY = $FF

.macro  cid
        .byte   $02             ; A = core number
.endmacro
.macro  take_x addr             ; TAKE addr,x
        .byte   $13
        .word   addr
.endmacro

        .bss
free:       .res 2              ; 1 = free, 0 = taken
_smp_owner: .res 2              ; core number, or NOBODY
count:      .res 2              ; how many times the owner has taken it

        .code
; void smp_init( void )
_smp_init:
        ldx     #1
@next:  lda     #NOBODY
        sta     _smp_owner,x
        lda     #0
        sta     count,x
        lda     #1
        sta     free,x
        dex
        bpl     @next
        rts

; uint8_t smp_core( void )
_smp_core:
        cid
        ldx     #0
        rts

; void __fastcall__ smp_take( uint8_t lock ), lock = 0 or 1
_smp_take:
        tax
        cid
        cmp     _smp_owner,x    ; mine already? Only this core can write its own number
        beq     @again          ; there, so the answer can't change under our feet.
@try:   take_x  free
        bcc     @try            ; an interrupt came first (only if not masked)
        cid
        sta     _smp_owner,x
@again: inc     count,x
        rts

; void __fastcall__ smp_give( uint8_t lock ): the owner only
_smp_give:
        tax
        dec     count,x
        bne     @still
        lda     #NOBODY         ; first the owner, then the lock
        sta     _smp_owner,x
        lda     #1
        sta     free,x
@still: rts

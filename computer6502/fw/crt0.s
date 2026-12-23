; Startup. Both cores begin here; CID (A = core number) tells them apart.
;   core 0  prepares RAM for the C code (BSS, DATA) and calls main()
;   core 1  is held in reset until core 0 releases it (board_init), when RAM is
;           ready. It has its own zero page and hardware stack in hardware, so
;           it only needs its own C stack, and calls display_main().

        .include "zeropage.inc"

        .import _main, _display_main, _vPortIRQ, zerobss, copydata
        .import __STACK0_TOP__, __STACK1_TOP__
        .export __STARTUP__ : absolute = 1

.macro  cid                     ; opcode $02, new in this 6502: A = core ID, sets Z
        .byte $02
.endmacro

        .segment "STARTUP"
reset:  sei
        cld
        ldx     #$FF
        txs
        cid
        bne     core1

        lda     #<__STACK0_TOP__
        sta     sp
        lda     #>__STACK0_TOP__
        sta     sp+1
        jsr     zerobss
        jsr     copydata
        jsr     _main
@stop:  jmp     @stop

core1:  lda     #<__STACK1_TOP__
        sta     sp
        lda     #>__STACK1_TOP__
        sta     sp+1
        jsr     _display_main
@stop:  jmp     @stop

nmi:    rti                     ; not connected

        .segment "VECTORS"
        .word   nmi, reset, _vPortIRQ

; The start of the program image, and the startup code.
; The boot ROM (boot/boot.s) checks the header and jumps to core0.
;   core 0  prepares RAM for the C code (BSS, DATA) and calls main()
;   core 1  is held in reset until core 0 releases it (by the FreeRTOS port), when RAM is
;           ready. Its zero page and hardware stack are its own, so it only
;           needs a C stack, and calls core1_main() (port/port.c).

        .include "zeropage.inc"

        .import _main, _core1_main, _vPortIRQ, zerobss, copydata
        .import __STACK0_TOP__, __STACK1_TOP__, __IMG_LAST__
        .export __STARTUP__ : absolute = 1
        .export jmpvec : absolute

; cc65 calls a function pointer by writing it into this JMP and calling that. The
; library keeps jmpvec in ordinary RAM, where two cores would overwrite each
; other's. Here it is in zero page: every core has its own, and the port saves
; the address with each task.
        .zeropage
jmpvec: .res 3

        .segment "HEADER"               ; see boot/boot.s
        .byte   "C65", 1
        .word   __IMG_LAST__
        .word   0                       ; the CRC: tools/image.py fills it in
        .word   core0, core1, _vPortIRQ

        .segment "STARTUP"              ; interrupts are off, the hardware stack is empty
core0:  lda     #<__STACK0_TOP__
        sta     sp
        lda     #>__STACK0_TOP__
        sta     sp+1
        jsr     zerobss
        jsr     copydata
        lda     #$4C            ; JMP
        sta     jmpvec
        jsr     _main
@stop:  jmp     @stop

core1:  lda     #<__STACK1_TOP__
        sta     sp
        lda     #>__STACK1_TOP__
        sta     sp+1
        lda     #$4C
        sta     jmpvec
        jsr     _core1_main
@stop:  jmp     @stop

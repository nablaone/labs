; uint32_t board_time_100us( void ): time since power-on in 100 us steps.
;
; Reading byte 0 of the counter latches the other three (rtl/wb_timer.v), so only
; one core at a time may do it. The kernel calls this in the middle of a task
; switch, where a critical section isn't allowed: hence a lock of its own.
        .include "zeropage.inc"
        .export _board_time_100us

TIM_COUNT = $F208

.macro  take addr               ; get the lock, or sleep until it is free: carry = 1
        .byte   $03
        .word   addr
.endmacro

        .data
lock:   .byte   1               ; 1 = free

        .code
_board_time_100us:
        php
        sei
@try:   take    lock
        bcc     @try
        ldy     TIM_COUNT
        ldx     TIM_COUNT+1
        lda     TIM_COUNT+2
        sta     sreg
        lda     TIM_COUNT+3
        sta     sreg+1
        lda     #1
        sta     lock
        tya
        plp
        rts

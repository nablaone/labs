; FreeRTOS port for the Atari 800 (6502), compiled with cc65: the context
; switch. See port.c for the saved-context layout.

        .include "zeropage.inc"

        .import _pxCurrentTCB, _xTaskIncrementTick, _vTaskSwitchContext
        .export _vPortYield, _vPortTickISR, _vPortStartFirstTask

POKMSK  = $10
IRQEN   = $D20E
IRQ_TIMER2 = $02
ISR_CSTACK_SIZE = 256

; The context switch copies the runtime's zero page as one block starting at
; sp. Check at link time that it really is one block in that order.
        .assert regbank + regbanksize - sp = zpspace, lderror, "cc65 zero page is not contiguous"

        .zeropage
pp:     .res 2                  ; copy pointer: the port's own, not part of a context

        .bss
cnt:    .res 1                  ; hardware-stack bytes being copied
isr_cstack: .res ISR_CSTACK_SIZE ; C stack for kernel calls made from here

        .code

; ---------------------------------------------------------------------------
; save: entered by jmp with IRQs masked and the hardware stack holding
; Y X A P PCL PCH (from S+1 up). Pushes the context onto the task's C stack,
; stores its address in pxCurrentTCB->pxTopOfStack, then switches to an empty
; hardware stack and the ISR C stack, ready to call the kernel.
; Written as a macro: a jsr would push its own return address into the copy.
; ---------------------------------------------------------------------------
.macro  SAVE_CONTEXT
        .local  hwloop, zploop
        tsx                     ; n = $FF - S = number of bytes in use
        txa
        eor     #$FF
        sta     cnt
        sec                     ; pp = sp - n
        lda     sp
        sbc     cnt
        sta     pp
        lda     sp+1
        sbc     #0
        sta     pp+1
        ldy     #0              ; copy $0100+S+1 .. $01FF to pp[0 .. n-1]
hwloop: lda     $0101,x         ; an NMI arriving now pushes below S: harmless
        sta     (pp),y
        iny
        inx
        cpx     #$FF
        bne     hwloop
        lda     pp              ; pp -= 1, store n
        bne     :+
        dec     pp+1
:       dec     pp
        ldy     #0
        lda     cnt
        sta     (pp),y
        sec                     ; pp -= zpspace, store the zero page
        lda     pp
        sbc     #zpspace
        sta     pp
        lda     pp+1
        sbc     #0
        sta     pp+1
        ldy     #zpspace-1
zploop: lda     sp,y
        sta     (pp),y
        dey
        bpl     zploop
        lda     _pxCurrentTCB   ; pxCurrentTCB->pxTopOfStack = pp
        sta     ptr1            ; (ptr1 is saved: free to use now)
        lda     _pxCurrentTCB+1
        sta     ptr1+1
        ldy     #0
        lda     pp
        sta     (ptr1),y
        iny
        lda     pp+1
        sta     (ptr1),y
        ldx     #$FF            ; the hardware stack is copied: start it afresh
        txs
        lda     #<(isr_cstack + ISR_CSTACK_SIZE)
        sta     sp
        lda     #>(isr_cstack + ISR_CSTACK_SIZE)
        sta     sp+1
.endmacro

; ---------------------------------------------------------------------------
; restore: load pxCurrentTCB's context and return into it. Never returns.
; ---------------------------------------------------------------------------
restore:
        lda     _pxCurrentTCB   ; pp = pxCurrentTCB->pxTopOfStack
        sta     pp
        lda     _pxCurrentTCB+1
        sta     pp+1
        ldy     #1
        lda     (pp),y
        tax
        dey
        lda     (pp),y
        sta     pp
        stx     pp+1
        ldy     #zpspace-1      ; zero page, including the task's sp
@zp:    lda     (pp),y
        sta     sp,y
        dey
        bpl     @zp
        clc                     ; pp += zpspace
        lda     pp
        adc     #zpspace
        sta     pp
        bcc     :+
        inc     pp+1
:       ldy     #0              ; n
        lda     (pp),y
        sta     cnt
        inc     pp              ; pp += 1
        bne     :+
        inc     pp+1
:       lda     cnt             ; S = $FF - n first, so an NMI can only push
        eor     #$FF            ; below the bytes being written
        tax
        txs
        ldy     #0
@hw:    lda     (pp),y
        sta     $0101,x
        iny
        inx
        cpx     #$FF
        bne     @hw
        pla
        tay
        pla
        tax
        pla
        rti                     ; pulls P (with the task's I flag) and PC

; ---------------------------------------------------------------------------
; void vPortStartFirstTask(void): start the task the scheduler picked.
; ---------------------------------------------------------------------------
_vPortStartFirstTask:
        sei
        jmp     restore

; ---------------------------------------------------------------------------
; void vPortYield(void): called from C (taskYIELD, blocking API calls).
; Builds the same frame an IRQ would, so one restore fits both.
; ---------------------------------------------------------------------------
_vPortYield:
        php                     ; P with the caller's I flag
        sei
        pha
        txa
        pha
        tya
        pha
        tsx                     ; jsr pushed (return address - 1); rti does not
        inc     $0105,x         ; add 1, so make it the real return address
        bne     :+
        inc     $0106,x
:       SAVE_CONTEXT
        jsr     _vTaskSwitchContext
        jmp     restore

; ---------------------------------------------------------------------------
; Tick: POKEY timer 2 IRQ, entered through the OS vector VTIMR2 with A already
; pushed by the OS's IRQ dispatcher (stack: A P PCL PCH).
; ---------------------------------------------------------------------------
_vPortTickISR:
        txa
        pha
        tya
        pha
        lda     POKMSK          ; acknowledge: clear the IRQEN bit, then set it again
        and     #<~IRQ_TIMER2
        sta     IRQEN
        lda     POKMSK
        sta     IRQEN
        cld                     ; C code expects binary mode
        SAVE_CONTEXT
        jsr     _xTaskIncrementTick
        cmp     #0
        beq     :+
        jsr     _vTaskSwitchContext
:       jmp     restore

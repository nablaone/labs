; FreeRTOS port for two 6502 cores, compiled with cc65: the context
; switch. See port.c for the saved-context layout.

        .include "zeropage.inc"

        .import _pxCurrentTCBs, _vTaskSwitchContext, _ucBoardISR, _vBoardSwitch, _vBoardBRK
        .import jmpvec
        .export _vPortYield, _vPortIRQ, _vPortStartFirstTask
        .export _ucPortSetMask, _vPortClearMask, _vPortYieldCore, _vPortWait

INT_RING = $F404

ISR_CSTACK_SIZE = 256

; The context switch copies the runtime's zero page as one block starting at
; sp. Check at link time that it really is one block in that order.
        .assert regbank + regbanksize - sp = zpspace, lderror, "cc65 zero page is not contiguous"

        .zeropage
; The port's own, not part of a context. Zero page: each core has its own.
pp:     .res 2                  ; copy pointer
cnt:    .res 1                  ; hardware-stack bytes being copied
_port_nesting: .res 1           ; critical sections this core is in
        .exportzp _port_nesting

        .bss
isr_cstack: .res 2 * ISR_CSTACK_SIZE ; a C stack per core for kernel calls made from here

.macro  cid                     ; A = core number
        .byte   $02
.endmacro

; The registers under an IRQ frame, the last part of every saved context
.macro  PUSH_REGS
        pha
        txa
        pha
        tya
        pha
        lda     jmpvec+1
        pha
        lda     jmpvec+2
        pha
.endmacro

        .code

; ---------------------------------------------------------------------------
; save: entered by jmp with IRQs masked and the hardware stack holding
; jmpvec Y X A P PCL PCH (from S+1 up). Pushes the context onto the task's C stack,
; stores its address in pxCurrentTCBs[core]->pxTopOfStack, then switches to an empty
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
        cid                     ; pxCurrentTCBs[core]->pxTopOfStack = pp
        asl     a
        tax
        lda     _pxCurrentTCBs,x
        sta     ptr1            ; (ptr1 is saved: free to use now)
        lda     _pxCurrentTCBs+1,x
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
        cid                     ; core 0: the first 256 bytes, core 1: the next
        clc
        adc     #>(isr_cstack + ISR_CSTACK_SIZE)
        sta     sp+1
.endmacro

; ---------------------------------------------------------------------------
; restore: load the context of this core's current task and return into it. The
; kernel's locks are free already, but nobody else touches this task: it is
; marked as running here. Never returns.
; ---------------------------------------------------------------------------
restore:
        cid                     ; pp = pxCurrentTCBs[core]->pxTopOfStack
        asl     a
        tax
        lda     _pxCurrentTCBs,x
        sta     pp
        lda     _pxCurrentTCBs+1,x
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
        sta     jmpvec+2
        pla
        sta     jmpvec+1
        pla
        tay
        pla
        tax
        pla
        rti                     ; pulls P (with the task's I flag) and PC

; ---------------------------------------------------------------------------
; void vPortStartFirstTask(void): start the task the scheduler picked. Each core
; does this once.
; ---------------------------------------------------------------------------
_vPortStartFirstTask:
        sei
        lda     #0
        sta     _port_nesting
        jmp     restore

; ---------------------------------------------------------------------------
; void vPortYield(void): called from C (taskYIELD, blocking API calls).
; Builds the same frame an IRQ would, so one restore fits both.
; ---------------------------------------------------------------------------
_vPortYield:
        php                     ; P with the caller's I flag
        sei
        PUSH_REGS
        tsx                     ; jsr pushed (return address - 1); rti does not
        inc     $0107,x         ; add 1, so make it the real return address
        bne     :+
        inc     $0108,x
:       SAVE_CONTEXT
        cid
        jsr     _vTaskSwitchContext     ; (core)
        jsr     _vBoardSwitch
        jmp     restore

; ---------------------------------------------------------------------------
; Interrupt: the CPU's IRQ vector points here. BRK uses the same vector; the B
; flag in the pushed P tells them apart. ucBoardISR (board.c) serves whatever
; device asked and says whether another task should run.
; ---------------------------------------------------------------------------
_vPortIRQ:
        PUSH_REGS
        cld                     ; C code expects binary mode
        tsx
        lda     $0106,x         ; the pushed P
        and     #$10
        bne     is_brk
        SAVE_CONTEXT
        jsr     _ucBoardISR
        cmp     #0
        beq     :+
        cid
        jsr     _vTaskSwitchContext     ; (core)
        jsr     _vBoardSwitch
:       jmp     restore

is_brk: jmp     _vBoardBRK

; uint8_t ucPortSetMask( void ): mask interrupts, return the old P
_ucPortSetMask:
        php
        pla
        sei
        ldx     #0
        rts

; void __fastcall__ vPortClearMask( uint8_t p ): unmask if they were on in p
_vPortClearMask:
        and     #$04
        bne     :+
        cli
:       rts

; void __fastcall__ vPortYieldCore( uint8_t core ): ring core 0 (bit 0) or 1 (bit 1)
_vPortYieldCore:
        clc
        adc     #1
        sta     INT_RING
        rts

; void vPortWait( void ): WAI
_vPortWait:
        .byte   $CB
        rts

; Firmware for the dual-core 6502 SoC (ca65 assembler, cc65 toolchain).
;
; One program for both cores. Both start at the reset vector; the CID
; instruction (A = core ID, new in this SoC's 6502) tells them apart. Core 1
; is held in reset until core 0 has set up everything shared, then:
;
;   phase 1  both cores add 1 to a shared 16-bit counter, 200 times each, with
;            LDA/ADC/STA - not atomic: updates get lost
;   phase 2  both cores INC a shared byte 100 times each - atomic (bus lock)
;   phase 3  like phase 1, but inside a spinlock (LSR lock): nothing lost
;   phase 4  core 0 draws the border, core 1 the X, at the same time
;
; Core 0 runs each phase itself and waits until core 1 reports it done.
; Zero page and stack are private to each core (see cpu/cpu6502_wb.v); shared
; variables live in RAM from $0200 up (.bss).

; ---- hardware ----------------------------------------------------------------
UART      = $D200          ; 16550 registers
UART_RBR  = UART+0         ; read: received byte          (DLAB = 0)
UART_THR  = UART+0         ; write: byte to send          (DLAB = 0)
UART_DLL  = UART+0         ; baud divisor, low            (DLAB = 1)
UART_IER  = UART+1         ; interrupt enable             (DLAB = 0)
UART_DLM  = UART+1         ; baud divisor, high           (DLAB = 1)
UART_LCR  = UART+3         ; line control, bit 7 = DLAB
UART_LSR  = UART+5         ; line status
LSR_DR    = $01            ;   a received byte is waiting
LSR_THRE  = $20            ;   transmitter holding register empty

VIDEO     = $D400          ; video registers
VID_CTRL  = VIDEO+0        ;   bit 0: enable
VID_BASE  = VIDEO+1        ;   2 bytes: where the picture is in RAM
VID_FRAME = VIDEO+4        ;   frame counter

CACHE_CTRL = $D500         ; flash cache: bit 0 enable
SYS_CORES = $D600          ; bit 1: core 1 runs

; CID: A = core ID, sets N and Z. Opcode $02 - undocumented on the NMOS 6502,
; so ca65 has no name for it: a macro emits the byte.
.macro  cid
        .byte $02
.endmacro

FB        = $A000          ; the picture: 320x200, 40 bytes a row, bit 7 = left
FB_ROWS   = 200

; ---- private variables: each core has its own zero page --------------------------
.zeropage
src:    .res 2             ; string pointer
dst:    .res 2             ; framebuffer pointer
px:     .res 2             ; plot: x, 0..319
py:     .res 1             ; plot: y, 0..199
i:      .res 2             ; loop counter
count:  .res 1             ; loop counter
last:   .res 1             ; core 1: the last phase it ran
key:    .res 1             ; the received key
got:    .res 1             ; 1 once a key has arrived

; ---- shared variables: in RAM, seen by both cores ---------------------------------
; At fixed addresses, so the testbench can find them (like a register map).
; Each in its own 8-byte cache line: the L1s keep copies, and a write to any
; byte of a line throws away the other core's copy of the WHOLE line. Packed
; together, a write to `done` would also evict the other core's `go` -
; "false sharing" (see the README).
lock     = $0400           ; spinlock: 1 = free, 0 = taken
go       = $0408           ; core 0 -> core 1: run this phase
done     = $0410           ; core 1 -> core 0: finished it
cnt_race = $0418           ; phase 1, 2 bytes
cnt_inc  = $0420           ; phase 2
cnt_lock = $0428           ; phase 3, 2 bytes

.bss                       ; shared too ($0200 up): the row table
rowlo:  .res FB_ROWS       ; address of each framebuffer row, low bytes
rowhi:  .res FB_ROWS       ; and high bytes

.segment "CODE"

.macro  print   str
        lda #<str
        sta src
        lda #>str
        sta src+1
        jsr puts
.endmacro

reset:  sei
        cld
        ldx #$FF                ; each core: its own stack, $01FF down
        txs
        cid                     ; A = core ID; Z set for core 0
        beq core0
        jmp core1

nmi:    rti

; ==== core 0: sets things up, runs the phases, reports ===========================
core0:  lda #1
        sta CACHE_CTRL          ; flash cache on
        lda #0
        sta got
        jsr uart_init
        print hello

        lda #1                  ; shared state, before core 1 can see it
        sta lock
        lda #0
        sta go
        sta done
        sta cnt_race
        sta cnt_race+1
        sta cnt_inc
        sta cnt_lock
        sta cnt_lock+1

        jsr fb_clear            ; the screen
        lda #<FB
        sta VID_BASE
        lda #>FB
        sta VID_BASE+1
        lda #1
        sta VID_CTRL
        jsr fb_rows

        lda #%10                ; let core 1 go
        sta SYS_CORES
        print started

        lda #1
        jsr phase
        lda #2
        jsr phase
        lda #3
        jsr phase
        lda #4
        jsr phase

        print m_race            ; "NO LOCK:  $hhhh OF $0190"
        lda cnt_race+1
        jsr puthex
        lda cnt_race
        jsr puthex
        print of400
        print m_inc             ; "INC:      $hh OF $C8"
        lda cnt_inc
        jsr puthex
        print of200
        print m_lock            ; "SPINLOCK: $hhhh OF $0190"
        lda cnt_lock+1
        jsr puthex
        lda cnt_lock
        jsr puthex
        print of400

        lda VID_FRAME           ; wait for a new frame: the whole picture is on screen
@frame: cmp VID_FRAME
        beq @frame
        print drawn

        lda #$01                ; interrupt when a byte arrives
        sta UART_IER
        cli
        print press
@wait:  lda got
        beq @wait
        print gotmsg
        lda key
        jsr putc
        print bye
halt:   jmp halt

; run phase A on both cores: start core 1, do our part, wait for core 1
phase:  pha
        lda #0
        sta done
        pla
        sta go                  ; core 1 sees this and starts
        jsr dispatch
@wait:  lda done
        beq @wait
        rts

; ==== core 1: wait for a phase, run it, report, repeat ============================
core1:  lda #0
        sta last
@poll:  lda go
        cmp last
        beq @poll
        sta last
        jsr dispatch
        inc done                ; atomic, though only core 1 writes it
        jmp @poll

; ==== the phases (both cores run the same code) ====================================
dispatch:
        lda go
        cmp #1
        beq race
        cmp #2
        beq atomic
        cmp #3
        beq locked
        cid                     ; 4: draw - core 0 the border, core 1 the X
        bne @x
        jmp draw_border
@x:     jmp draw_x

; phase 1: LDA / ADC / STA. Between our LDA and STA the other core can do the
; same; then both store the same value and one increment is lost.
race:   lda #200
        sta count
@loop:  lda cnt_race
        clc
        adc #1
        sta cnt_race
        lda cnt_race+1
        adc #0
        sta cnt_race+1
        dec count
        bne @loop
        rts

; phase 2: INC on memory - read, write, write with the bus locked: atomic.
atomic: lda #100
        sta count
@loop:  inc cnt_inc
        dec count
        bne @loop
        rts

; phase 3: phase 1 inside a spinlock.
locked: lda #200
        sta count
@loop:  jsr take
        lda cnt_lock
        clc
        adc #1
        sta cnt_lock
        lda cnt_lock+1
        adc #0
        sta cnt_lock+1
        jsr give
        dec count
        bne @loop
        rts

; the spinlock. LSR on memory is a locked read-modify-write, so it is an atomic
; test-and-clear: carry = old bit 0 (1 = it was free), and the byte becomes 0
; (taken). Only one core can see carry = 1.
take:   lsr lock
        bcc take                ; taken by the other core: try again
        rts                     ; A is not touched

give:   lda #1
        sta lock
        rts

; ---- UART ----------------------------------------------------------------------
uart_init:
        lda #$80                ; DLAB = 1: divisor registers
        sta UART_LCR
        lda #14                 ; divisor 14: 25.175 MHz / 16 / 14 = 112400 baud (115200 - 2.4 %)
        sta UART_DLL
        lda #0
        sta UART_DLM
        lda #$03                ; DLAB = 0, 8 data bits, no parity, 1 stop bit
        sta UART_LCR
        rts

putc:   pha                     ; send A: wait until the transmitter can take it
@wait:  lda UART_LSR
        and #LSR_THRE
        beq @wait
        pla
        sta UART_THR
        rts

puthex: pha                     ; send A as two hex digits
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @digit
        pla
        and #$0F
@digit: cmp #10                 ; 0-9 -> '0'-'9', 10-15 -> 'A'-'F'
        bcc @num
        adc #6                  ; carry is set: + 7
@num:   adc #'0'
        jmp putc

puts:   ldy #0                  ; send the 0-terminated string at (src)
@next:  lda (src),y
        beq @end
        jsr putc
        iny
        bne @next
@end:   rts

; IRQ: the UART has received a byte. Reading RBR clears the interrupt.
irq:    pha
        lda UART_RBR
        sta key
        lda #1
        sta got
        pla
        rti

; ---- framebuffer ---------------------------------------------------------------
fb_clear:                       ; 8000 bytes = 31 pages + 64
        lda #<FB
        sta dst
        lda #>FB
        sta dst+1
        lda #0
        tay
        ldx #31
@page:  sta (dst),y
        iny
        bne @page
        inc dst+1
        dex
        bne @page
        ldx #64
@rest:  sta (dst),y
        iny
        dex
        bne @rest
        rts

fb_rows:                        ; rowlo/rowhi[y] = FB + y * 40
        lda #<FB
        sta dst
        lda #>FB
        sta dst+1
        ldx #0
@row:   lda dst
        sta rowlo,x
        lda dst+1
        sta rowhi,x
        clc
        lda dst
        adc #40
        sta dst
        bcc @same
        inc dst+1
@same:  inx
        cpx #FB_ROWS
        bne @row
        rts

plot:                           ; set the pixel (px, py)
        ldx py
        lda rowlo,x
        sta dst
        lda rowhi,x
        sta dst+1
        lda px+1                ; byte in the row = px / 8 (px is 9 bits)
        lsr a
        lda px
        ror a
        lsr a
        lsr a
        tay
        lda px
        and #7
        tax
        lda bitmask,x
        jsr take                ; the screen is shared: lock around read-modify-write
        ora (dst),y             ;   (take leaves A alone)
        sta (dst),y
        jsr give
        rts

bitmask: .byte $80, $40, $20, $10, $08, $04, $02, $01

draw_border:
        lda #0                  ; top and bottom: x = 0..319
        sta px
        sta px+1
@h:     lda #0
        sta py
        jsr plot
        lda #FB_ROWS-1
        sta py
        jsr plot
        inc px
        bne @hnext
        inc px+1
@hnext: lda px+1                ; until px = 320 ($140)
        cmp #>320
        bne @h
        lda px
        cmp #<320
        bne @h
        lda #0                  ; left and right: y = 0..199
        sta py
@v:     lda #0
        sta px
        sta px+1
        jsr plot
        lda #<319
        sta px
        lda #>319
        sta px+1
        jsr plot
        inc py
        lda py
        cmp #FB_ROWS
        bne @v
        rts

draw_x:                         ; (60 + i, i) and (259 - i, i), i = 0..199
        lda #0
        sta i
@loop:  lda i
        sta py
        clc
        adc #60
        sta px
        lda #0
        adc #0
        sta px+1
        jsr plot
        sec
        lda #<259
        sbc i
        sta px
        lda #>259
        sbc #0
        sta px+1
        jsr plot
        inc i
        lda i
        cmp #FB_ROWS
        bne @loop
        rts


; ---- text ----------------------------------------------------------------------
hello:   .byte "HELLO FROM THE DUAL 6502 SOC", 13, 10, 0
started: .byte "CORE 1 RELEASED", 13, 10, 0
m_race:  .byte "NO LOCK:  $", 0
m_inc:   .byte "INC:      $", 0
m_lock:  .byte "SPINLOCK: $", 0
of400:   .byte " OF $0190", 13, 10, 0
of200:   .byte " OF $C8", 13, 10, 0
drawn:   .byte "VIDEO: CORE 0 DREW THE BORDER, CORE 1 THE X", 13, 10, 0
press:   .byte "PRESS A KEY: ", 0
gotmsg:  .byte 13, 10, "GOT ", 0
bye:     .byte 13, 10, "BYE", 13, 10, 0

; ==== vectors ===================================================================
.segment "VECTORS"
        .word nmi, reset, irq

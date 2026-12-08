    .section .text.init
    .global _start
_start:
    csrr  t0, mhartid          /* Park every hart except hart 0. */
    bnez  t0, park
    la    sp, __stack_top
    la    t0, freertos_risc_v_trap_handler
    csrw  mtvec, t0
    la    t0, __bss_start      /* Zero .bss. */
    la    t1, __bss_end
1:  bgeu  t0, t1, 2f
    sw    zero, 0(t0)
    addi  t0, t0, 4
    j     1b
2:  call  main
park:
    wfi
    j     park

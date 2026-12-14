    .section .text.start
    .globl _start
_start: j boot
    .balign 4
trap: j trap
irq:  j irq
    .balign 4
boot: li sp, 0x01010000
    call main
1:  j 1b

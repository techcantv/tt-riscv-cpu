#include "tcr.h"
#ifndef UDIV
#define UDIV 433
#endif
int main(void) {
    UART_DIV = UDIV;
    puts_("Hello from a RISC-V CPU on Tiny Tapeout!\n");
    GPIO_OUT = GPIO_IN;
    return 0;
}

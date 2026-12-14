#include "tcr.h"
#ifndef UDIV
#define UDIV 433
#endif
int main(void) {
    UART_DIV = UDIV;
    puts_("Primes:");
    for (uint32_t n = 2, found = 0; found < 25; n++) {
        uint32_t d = 2;
        while (d * d <= n && n % d) d++;
        if (d * d > n) { putc_(' '); putu(n); found++; }
    }
    putc_('\n');
    return 0;
}

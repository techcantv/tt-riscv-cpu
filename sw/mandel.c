// ASCII Mandelbrot in 4.12 fixed point (RV32I has no multiply: the compiler calls __mulsi3)
#include "tcr.h"
#ifndef UDIV
#define UDIV 433
#endif
#ifndef W
#define W 40
#endif
#ifndef H
#define H 16
#endif
#ifndef ITER
#define ITER 24
#endif
int main(void) {
    UART_DIV = UDIV;
    static const char pal[] = " .:-=+*#%@";
    uint32_t t0 = rdcycle();
    for (int y = 0; y < H; y++) {
        int32_t ci = -4915 + y * (9830 / (H - 1));          // -1.2 .. 1.2
        for (int x = 0; x < W; x++) {
            int32_t cr = -8602 + x * (11059 / (W - 1));     // -2.1 .. 0.6
            int32_t zr = 0, zi = 0, i = 0;
            while (i < ITER) {
                int32_t r2 = (zr * zr) >> 12, i2 = (zi * zi) >> 12;
                if (r2 + i2 > 4 * 4096) break;
                zi = ((zr * zi) >> 11) + ci;
                zr = r2 - i2 + cr;
                i++;
            }
            putc_(pal[i >= ITER ? 9 : i % 9]);
        }
        putc_('\n');
    }
    puts_("cycles: "); putu(rdcycle() - t0); putc_('\n');
    return 0;
}

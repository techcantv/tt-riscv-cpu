#pragma once
#include <stdint.h>
#ifdef TINYQV
#define UART_TX (*(volatile uint32_t *)0x8000018u)
#define UART_ST (*(volatile uint32_t *)0x800001Cu)
static inline uint32_t mul16(uint32_t a, uint32_t b){ uint32_t r; __asm__(".insn r 0x33, 0, 2, %0, %1, %2":"=r"(r):"r"(a),"r"(b)); return r; }
#define UINIT
#else
#define UART_TX (*(volatile uint32_t *)0x80000000u)
#define UART_ST (*(volatile uint32_t *)0x80000000u)
#define UINIT (*(volatile uint32_t *)0x8000000Cu) = 15
#endif
#if defined(TINYQV) && defined(INLINE_MUL)
static inline int32_t MUL(int32_t a,int32_t b){ return (int32_t)(mul16(a,b)+(mul16(a,(uint32_t)b>>16)<<16)); }
#else
#define MUL(a,b) ((a)*(b))
#endif
static inline void putc_(char c){ while (UART_ST & 1); UART_TX = (uint8_t)c; }

// TechCan RV32I chip peripherals
#pragma once
#include <stdint.h>
#define UART_DATA (*(volatile uint32_t *)0x80000000u)
#define GPIO_OUT  (*(volatile uint32_t *)0x80000004u)
#define GPIO_IN   (*(volatile uint32_t *)0x80000008u)
#define UART_DIV  (*(volatile uint32_t *)0x8000000Cu)
static inline void putc_(char c) { while (UART_DATA & 1) ; UART_DATA = (uint8_t)c; }
static inline void puts_(const char *s) { while (*s) putc_(*s++); }
static inline uint32_t rdcycle(void) { uint32_t c; __asm__ volatile("rdcycle %0" : "=r"(c)); return c; }
static void putu(uint32_t v) { char b[11]; int i = 10; b[i] = 0; do { b[--i] = '0' + v % 10; v /= 10; } while (v); puts_(b + i); }

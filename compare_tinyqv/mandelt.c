#include "plat.h"
#ifdef TINYQV
static inline int32_t SQ(int32_t a){ uint32_t u=a<0?-a:a; return (int32_t)mul16(u,u); }
static inline int32_t MS(int32_t a,int32_t b){ return (int32_t)(mul16(a,b+32768)-((uint32_t)a<<15)); }
#else
#define SQ(a) ((a)*(a))
#define MS(a,b) ((a)*(b))
#endif
int main(void){ UINIT; static const char pal[]=" .:-=+*#% .:-=+*#% .:-=+@"; putc_('S'); int32_t ci=-4915;   // pal[i], i = 0..24: no division
 for(int y=0;y<16;y++,ci+=655){ int32_t cr=-8602;
  for(int x=0;x<40;x++,cr+=283){ int32_t zr=0,zi=0,i=0;
   while(i<24){ int32_t r2=SQ(zr)>>12,i2=SQ(zi)>>12; if(r2+i2>4*4096)break; zi=(MS(zr,zi)>>11)+ci; zr=r2-i2+cr; i++; }
   putc_(pal[i]); } putc_('\n'); } putc_('E'); return 0; }

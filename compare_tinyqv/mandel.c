#include "plat.h"
int main(void){ UINIT; static const char pal[]=" .:-=+*#%@"; putc_('S');
 for(int y=0;y<16;y++){ int32_t ci=-4915+y*(9830/15);
  for(int x=0;x<40;x++){ int32_t cr=-8602+x*(11059/39),zr=0,zi=0,i=0;
   while(i<24){ int32_t r2=MUL(zr,zr)>>12,i2=MUL(zi,zi)>>12; if(r2+i2>4*4096)break; zi=(MUL(zr,zi)>>11)+ci; zr=r2-i2+cr; i++; }
   putc_(pal[i>=24?9:i%9]); } putc_('\n'); } putc_('E'); return 0; }

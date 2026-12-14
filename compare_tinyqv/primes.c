#include "plat.h"
int main(void){ UINIT; putc_('S'); uint32_t n=0; for(uint32_t p=2;p<600;p++){ uint32_t d=2; for(;d*d<=p;d++) if(p%d==0) break; if(d*d>p) n++; }
 putc_('0'+n/100); putc_('0'+n/10%10); putc_('0'+n%10); putc_('\n'); putc_('E'); return 0; }

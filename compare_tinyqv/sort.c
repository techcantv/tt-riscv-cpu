#include "plat.h"
static uint32_t a[64];
int main(void){ UINIT; putc_('S'); uint32_t s=12345; for(int i=0;i<64;i++){ s^=s<<13; s^=s>>17; s^=s<<5; a[i]=s; }
 for(int i=1;i<64;i++){ uint32_t v=a[i]; int j=i-1; while(j>=0&&a[j]>v){ a[j+1]=a[j]; j--; } a[j+1]=v; }
 int ok=1; for(int i=1;i<64;i++) ok&=a[i-1]<=a[i]; putc_(ok?'Y':'N'); putc_('\n'); putc_('E'); return 0; }

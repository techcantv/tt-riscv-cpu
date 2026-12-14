#include "plat.h"
uint32_t __mulsi3(uint32_t a,uint32_t b){ return mul16(a,b)+(mul16(a,b>>16)<<16); }
static uint32_t udm(uint32_t n,uint32_t d,uint32_t*r_){ uint32_t q=0,r=0; for(int i=31;i>=0;i--){ r=(r<<1)|((n>>i)&1); if(r>=d){r-=d;q|=1u<<i;} } *r_=r; return q; }
uint32_t __udivsi3(uint32_t n,uint32_t d){uint32_t r;return udm(n,d,&r);} uint32_t __umodsi3(uint32_t n,uint32_t d){uint32_t r;udm(n,d,&r);return r;}
int32_t __divsi3(int32_t n,int32_t d){uint32_t r,q=udm(n<0?-(uint32_t)n:n,d<0?-(uint32_t)d:d,&r);return((n<0)^(d<0))?-(int32_t)q:(int32_t)q;}
int32_t __modsi3(int32_t n,int32_t d){uint32_t r;udm(n<0?-(uint32_t)n:n,d<0?-(uint32_t)d:d,&r);return n<0?-(int32_t)r:(int32_t)r;}

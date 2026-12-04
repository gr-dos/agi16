/*
 * int21cnt.h - count INT 21h calls (src/int21cnt.asm), for /int24test
 */

#ifndef AGI16_INT21CNT_H
#define AGI16_INT21CNT_H

void __cdecl cnt21_start(void);
unsigned __cdecl cnt21_stop(void);

#endif

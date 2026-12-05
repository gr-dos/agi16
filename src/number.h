/*
 * number.h - strict unsigned numbers, for switches and the key script
 */

#ifndef AGI16_NUMBER_H
#define AGI16_NUMBER_H

/* Parses all of s as an unsigned number: decimal digits (leading zeros
   are still decimal), or "0x" or "0X" and hex digits. No sign, space or
   other character, nothing empty, and nothing above max. Returns 1 and
   sets *n, or 0. */
int num_parse(const char *s, unsigned long max, unsigned long *n);

#endif

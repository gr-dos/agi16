/*
 * number.c - strict unsigned numbers (number.h)
 *
 * strtoul accepts a sign, leading spaces and, with base 0, octal; and it
 * saturates rather than failing when it overflows. None of that is
 * wanted here, so the digits are read one by one, checking for overflow
 * before each step.
 */

#include "number.h"

int num_parse(const char *s, unsigned long max, unsigned long *n)
{
    unsigned base = 10;
    unsigned long v = 0;

    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) {
        base = 16;
        s += 2;
    }
    if (*s == '\0')
        return 0;
    for (; *s != '\0'; s++) {
        unsigned d;

        if (*s >= '0' && *s <= '9')
            d = (unsigned)(*s - '0');
        else if (base == 16 && *s >= 'a' && *s <= 'f')
            d = (unsigned)(*s - 'a' + 10);
        else if (base == 16 && *s >= 'A' && *s <= 'F')
            d = (unsigned)(*s - 'A' + 10);
        else
            return 0;
        if (d > max || v > (max - d) / base)    /* v * base + d > max */
            return 0;
        v = v * base + d;
    }
    *n = v;
    return 1;
}

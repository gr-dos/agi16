/*
 * error.c - fatal errors and machine restoration (agi16.h)
 */

#include <stdio.h>
#include <stdlib.h>
#include <libc16.h>

#include "agi16.h"
#include "gfx.h"
#include "timer.h"

unsigned machine_changed;

static FILE *errfp;

void machine_restore(void)
{
    /* In the reverse order of installation (docs/HARDWARE.md): the video
       mode, then the timer; the speaker, when the sound module arrives,
       goes first. */
    gfx_restore();
    timer_restore();
    machine_changed = 0;
}

void err_to_stdout(void)
{
    errfp = stdout;
}

void err_begin(void)
{
    machine_restore();
    if (errfp == NULL)
        errfp = stderr;
    fputs("agi16: ", errfp);
}

void err_str(const char *s)
{
    fputs(s, errfp);
}

void err_uint(unsigned long n)
{
    char buf[12];

    fputs(libc16_ultoa(n, buf, 10), errfp);
}

void err_hex(unsigned long n, int digits)
{
    char buf[12];
    int i;

    buf[0] = '0';
    buf[1] = 'x';
    if (digits > 8)
        digits = 8;
    for (i = digits - 1; i >= 0; i--) {
        buf[2 + i] = "0123456789ABCDEF"[(unsigned)n & 15];
        n >>= 4;
    }
    buf[2 + digits] = '\0';
    fputs(buf, errfp);
}

void err_end(int status)
{
    fputs("\n", errfp);
    exit(status);
}

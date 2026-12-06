/*
 * error.c - fatal errors and machine restoration (agi16.h)
 */

#include <stdio.h>
#include <stdlib.h>
#include <libc16.h>

#include "agi16.h"
#include "gfx.h"
#include "snd.h"
#include "timer.h"

unsigned machine_changed;
int machine_fault_atexit;

static FILE *errfp;

void machine_restore(void)
{
    /* In the reverse order of installation (docs/HARDWARE.md): the
       speaker first, with the playback detached so the handler stops
       stepping it, then the video mode, then the timer. */
    snd_restore();
    gfx_restore();
    timer_restore();
    machine_changed = 0;
}

/* machine_restore() at exit too, so that an exit path that forgets it
   cannot leave the machine changed. */
static void __cdecl restore_at_exit(void)
{
    machine_restore();
}

void machine_guard(void)
{
    static int registered;

    if (registered)
        return;
    if (machine_fault_atexit || atexit(restore_at_exit) != 0) {
        err_begin();
        err_str("cannot register the exit handler");
        err_end(EXIT_NOMEM);
    }
    registered = 1;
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

void err_break(void)
{
    err_begin();
    err_str("stopped by Ctrl-Break");
    err_end(EXIT_BREAK);
}

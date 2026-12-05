/*
 * timer.c - installing and restoring the 60 Hz timer (timer.h)
 */

#include <stdio.h>
#include <stdlib.h>
#include <dos.h>
#include <libc16.h>

#include "agi16.h"
#include "timer.h"

#define BIOS_TICKS (*(volatile unsigned long __far *)MK_FP(0x40, 0x6C))

int timer_fault_atexit;

/* machine_restore() at exit too, so that an exit path that forgets it
   cannot leave INT 8 pointing into freed memory. machine_restore() is
   idempotent. */
static void __cdecl restore_at_exit(void)
{
    machine_restore();
}

void timer_install(void)
{
    static int registered;

    /* Registered before anything changes: if it cannot be, nothing has. */
    if (!registered) {
        if (timer_fault_atexit || atexit(restore_at_exit) != 0) {
            err_begin();
            err_str("cannot register the exit handler");
            err_end(EXIT_NOMEM);
        }
        registered = 1;
    }
    tmr_install(&machine_changed);
}

void timer_restore(void)
{
    tmr_remove(&machine_changed);
}

unsigned long timer_ticks(void)
{
    return tmr_ticks();
}

unsigned long timer_bios_ticks(void)
{
    unsigned long a, b;

    do {
        a = BIOS_TICKS;
        b = BIOS_TICKS;
    } while (a != b);
    return a;
}

static void put(const char *what, unsigned long n)
{
    char buf[12];

    fputs(what, stdout);
    fputs(libc16_ultoa(n, buf, 10), stdout);
    fputs("\n", stdout);
}

static void put_yes(const char *what, int yes)
{
    fputs(what, stdout);
    fputs(yes ? "yes\n" : "no\n", stdout);
}

void timer_test(void)
{
    unsigned long bios;

    timer_install();
    put("installed: ", machine_changed);
    timer_install();
    put("installed again: ", machine_changed);
    put_yes("vector is agi16's: ", tmr_vector() == tmr_handler());
    put_yes("previous is agi16's: ", tmr_prev() == tmr_handler());
    /* Six ticks, or give up after a second of BIOS time. A handler that
       chained to itself would never get here. */
    bios = timer_bios_ticks();
    while (timer_ticks() < 6 && timer_bios_ticks() - bios < 19)
        ;
    put_yes("ticking: ", timer_ticks() >= 6);
    timer_restore();
    put("restored: ", machine_changed);
    put_yes("vector is agi16's: ", tmr_vector() == tmr_handler());
    timer_restore();
    put("restored again: ", machine_changed);
    exit(EXIT_OK);
}

/*
 * timer.c - installing and restoring the 60 Hz timer (timer.h)
 */

#include <stdlib.h>
#include <dos.h>

#include "agi16.h"
#include "timer.h"

#define PIT_DIVISOR   19886     /* 60.001 Hz (HARDWARE.md) */
#define PIT_MODE2     0x34      /* channel 0, low then high, rate generator */
#define PIT_MODE3     0x36      /* channel 0, low then high, square wave */

#define BIOS_TICKS (*(volatile unsigned long __far *)MK_FP(0x40, 0x6C))

/* machine_restore() at exit too, so that no exit path can leave INT 8
   pointing into freed memory. machine_restore() is idempotent. */
static void __cdecl restore_at_exit(void)
{
    machine_restore();
}

void timer_install(void)
{
    static int registered;

    if (!registered) {
        atexit(restore_at_exit);
        registered = 1;
    }
    tmr_hook();
    machine_changed |= MC_INT8;
    tmr_pit(PIT_MODE2, PIT_DIVISOR);
    machine_changed |= MC_PIT;
}

void timer_restore(void)
{
    if (machine_changed & MC_PIT) {
        tmr_pit(PIT_MODE3, 0);          /* the BIOS's 18.2 Hz */
        machine_changed &= ~MC_PIT;
    }
    if (machine_changed & MC_INT8) {
        tmr_unhook();
        machine_changed &= ~MC_INT8;
    }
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

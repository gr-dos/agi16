/*
 * timer.h - the 60 Hz timer (src/int8.asm, src/timer.c;
 * docs/HARDWARE.md, "Timer interrupt contract")
 */

#ifndef AGI16_TIMER_H
#define AGI16_TIMER_H

#define TIMER_HZ        60
#define TICKS_PER_DELAY 3       /* v10 counts twentieths of a second */

/* Hooks INT 8 and sets PIT channel 0 to 60 Hz, recording each step in
   machine_changed, so that machine_restore() undoes them. */
void timer_install(void);

/* Undoes timer_install's recorded steps in reverse order: the PIT rate,
   then the INT 8 vector. Called by machine_restore(). */
void timer_restore(void);

/* Ticks since timer_install (60.001 a second). */
unsigned long timer_ticks(void);

/* The BIOS tick count (0040:006Ch), about 18.2 a second, which the
   handler keeps going by chaining. */
unsigned long timer_bios_ticks(void);

/* src/int8.asm */
void __cdecl tmr_hook(void);
void __cdecl tmr_unhook(void);
void __cdecl tmr_pit(unsigned control, unsigned divisor);
unsigned long __cdecl tmr_ticks(void);

#endif

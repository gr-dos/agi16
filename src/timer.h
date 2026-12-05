/*
 * timer.h - the 60 Hz timer (src/int8.asm, src/timer.c;
 * docs/HARDWARE.md, "Timer interrupt contract")
 */

#ifndef AGI16_TIMER_H
#define AGI16_TIMER_H

#define TIMER_HZ        60
#define TICKS_PER_DELAY 3       /* v10 counts twentieths of a second */

/* Registers machine_restore() with atexit (exiting with status 3 if it
   cannot, before changing anything), then hooks INT 8 and sets PIT
   channel 0 to 60 Hz, setting MC_INT8 and MC_PIT in machine_changed, all
   with interrupts off. Does nothing if the timer is already installed.
   It assumes the BIOS's own PIT setting on entry (docs/HARDWARE.md). */
void timer_install(void);

/* Undoes timer_install's recorded steps in reverse order, with
   interrupts off: the PIT rate, then the INT 8 vector. Makes no DOS or
   BIOS call. Called by machine_restore(). */
void timer_restore(void);

/* /fault:atexit: make timer_install's atexit registration fail. */
extern int timer_fault_atexit;

/* /timertest: install twice, check the vector and that it ticks,
   restore twice, report each step, and exit. */
void timer_test(void);

/* Ticks since timer_install (60.001 a second). */
unsigned long timer_ticks(void);

/* The BIOS tick count (0040:006Ch), about 18.2 a second, which the
   handler keeps going by chaining. */
unsigned long timer_bios_ticks(void);

/* src/int8.asm */
void __cdecl tmr_install(unsigned __far *changed);
void __cdecl tmr_remove(unsigned __far *changed);
unsigned long __cdecl tmr_ticks(void);
void __far * __cdecl tmr_prev(void);
void __far * __cdecl tmr_vector(void);
void __far * __cdecl tmr_handler(void);

#endif

/*
 * agi16.h - exit statuses, fatal errors and machine restoration
 * (docs/ARCHITECTURE.md, "Malformed input"; docs/HARDWARE.md)
 */

#ifndef AGI16_AGI16_H
#define AGI16_AGI16_H

/* Exit statuses (docs/ARCHITECTURE.md) */
#define EXIT_OK      0      /* the game quit normally */
#define EXIT_USAGE   1      /* a usage error, or no EGA: nothing changed */
#define EXIT_DATA    2      /* a data error, including critical errors */
#define EXIT_NOMEM   3      /* out of memory */
#define EXIT_BREAK   4      /* stopped with Ctrl-Break */

/*
 * What agi16 has changed in the machine, one bit each, set by the module
 * that changes it, in the order of docs/HARDWARE.md ("Installation and
 * restoration"), and cleared once it is undone. The speaker bit arrives
 * with the sound module. The INT 23h and INT 24h vectors need
 * no bit: DOS restores both from the PSP when agi16 exits.
 */
extern unsigned machine_changed;

#define MC_INT8   0x0001        /* the INT 8 vector (timer.c) */
#define MC_PIT    0x0002        /* PIT channel 0's rate (timer.c) */
#define MC_VIDEO  0x0004        /* the video mode (gfx_ega.c) */
#define MC_SPEAKER 0x0008       /* the speaker may sound (snd.c) */

/* Registers machine_restore() with atexit, once. Every module calls it
   before it first changes the machine, so that the safeguard is there
   whichever module comes first. If it cannot be registered, agi16 exits
   with status 3, having changed nothing. */
void machine_guard(void);

/* /fault:atexit: make machine_guard's registration fail. */
extern int machine_fault_atexit;

/* Undoes everything in machine_changed. Safe to call more than once. It
   makes no DOS call, because the INT 24h handler calls it before letting
   DOS abort agi16 (docs/HARDWARE.md, "Critical errors"); BIOS calls are
   allowed there. */
void machine_restore(void);

/*
 * A fatal error, written as "agi16: " followed by the pieces, then a
 * newline. err_begin() calls machine_restore() first, so the message
 * appears in the user's text mode. err_end() exits with the status.
 *
 *     err_begin();
 *     err_str(path); err_str(": not an AGI directory file");
 *     err_end(EXIT_DATA);
 */
void err_begin(void);
void err_str(const char *s);
void err_uint(unsigned long n);
void err_hex(unsigned long n, int digits);      /* "0x" and digits */
void err_end(int status);
#pragma aux err_end aborts;

/* "stopped by Ctrl-Break", status 4: from INT 23h or the keyboard */
void err_break(void);
#pragma aux err_break aborts;

/* Write diagnostics to standard output instead of standard error, for
   the DOS tests (/errout), which cannot redirect standard error. */
void err_to_stdout(void);

#endif

/*
 * debug.h - test-only output: the logical dump (docs/ARCHITECTURE.md,
 * "Logical dumps")
 */

#ifndef AGI16_DEBUG_H
#define AGI16_DEBUG_H

/* /dump:FILE: written at each dump line of the key script and at the
   end of the run; NULL for none. */
extern const char *debug_dump_path;

/* Adds a record of the state at cycle to the dump file: the first call
   creates it, later ones append. */
void debug_dump(const char *path, unsigned long cycle);

/* Closes the dump file, if a record was written. */
void debug_dump_close(void);

/* /keys:FILE (docs/ARCHITECTURE.md, "The key script"); NULL for none */
extern const char *debug_keys_path;

/* Reads and checks the key script, before anything changes; a bad one
   is a usage error. video: whether capture lines can work. */
void debug_keys_load(int video);

/* The start of cycle n: the script's keys for it become available */
void debug_cycle_begin(unsigned long n);

/* The script's next key for this cycle (AH scan, AL ASCII), 0 if none
   is left */
int debug_keys_next(unsigned *ax);

/* The script's next reply line for this cycle (a key for a waiting
   window), 0 if none is left; the cycle's dump and capture lines before
   it in the script are done first, with the window on the screen */
int debug_reply_next(unsigned *ax);

/* Something waits for a reply and the script has no reply for it: a
   usage error. what says what waits, e.g. "a window waits for Enter or
   Esc". */
void debug_no_reply(const char *what);
#pragma aux debug_no_reply aborts;

/* The end of the cycle, after the screen is updated, or when quit ends
   it early: the script's dump and capture lines for it. Does nothing if
   they are done already. */
void debug_cycle_end(void);

#endif

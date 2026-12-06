/*
 * logic.h - the logic interpreter (docs/ARCHITECTURE.md, "logic")
 */

#ifndef AGI16_LOGIC_H
#define AGI16_LOGIC_H

/* The deepest chain of call / call.v (docs/ARCHITECTURE.md, "Malformed
   input"; 2.936's own limit is still to be observed). */
#define CALL_DEPTH_MAX 32

/* Checks the bytecode of a logic that res_load has loaded: every command
   known, its operands within the bytecode, every if / else / goto
   destination the start of a command or the end, not and or well
   formed, and said's words within the bytecode. A failure is a data
   error. */
void logic_scan(unsigned num, const unsigned char *res, unsigned len);

/* Message num of a loaded logic, or NULL if there is none (for %m and
   %g in a window's text) */
const char *logic_message(unsigned lnum, unsigned num);

/* The timer tick at which this cycle began (after its wait), for the
   dump's SND section */
unsigned long logic_cycle_tick(void);

/* Print each command as it runs (/trace). */
extern int logic_trace;

/* Run cycles back to back, ignoring v10 (/fast). */
extern int logic_fast;

/* At the end of the run, print the cycles run, the timer ticks and the
   BIOS ticks that passed (/stats). */
extern int logic_stats;

/*
 * Runs the game: installs the 60 Hz timer, and with video set, mode 0Dh
 * (without it, /nogfx); then runs logic 0 once per cycle, each cycle
 * starting v10 twentieths of a second after the last (back to back with
 * /fast). Stops with status 0 after max_cycles cycles (0: no limit) or
 * at quit, blitting the last frame and writing the capture (/capture).
 * Sets f9 (sound on) at start, as NAGI does.
 */
void logic_run(unsigned long max_cycles, int video);

#endif

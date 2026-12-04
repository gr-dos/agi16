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

/* Print each command as it runs (/trace). */
extern int logic_trace;

/*
 * Runs the game without video (/nogfx): logic 0 once per cycle, cycles
 * back to back. Stops with status 0 after max_cycles cycles (0: no
 * limit) or at quit. The commands of modules not written yet (pictures,
 * objects, text, input, sound) are traced and otherwise skipped.
 */
void logic_run_nogfx(unsigned long max_cycles);

#endif

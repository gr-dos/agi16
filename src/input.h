/*
 * input.h - the keyboard: arrow keys, set.key controllers, v19, and
 * Ctrl-Break (docs/ARCHITECTURE.md, "Main loop"; docs/HARDWARE.md, "Input")
 */

#ifndef AGI16_INPUT_H
#define AGI16_INPUT_H

#define CONTROLLERS 50

/* The start of a cycle (main loop step 3): the controllers and v19 are
   cleared (NAGI). */
void input_cycle_start(void);

/* new.room: the controllers cleared (NAGI) */
void input_new_room(void);

/* Reads every key waiting (from the key script with /keys, else from
   the BIOS) and acts on it. Called at the start of a cycle and while it
   waits out its delay. Ctrl-Break ends agi16 with status 4; with /keys
   the keyboard is still read, for Ctrl-Break alone. */
void input_poll(void);

/* set.key: a key whose code (input.c) is ascii + 256 * scan sets
   controller c for the cycle it is pressed in (NAGI). */
void input_set_key(unsigned ascii, unsigned scan, unsigned c);

/* controller(c) */
int input_controller(unsigned c);

/* Acts on one key as INT 16h gives it: AH scan code, AL ASCII code */
void input_key(unsigned ax);

#endif

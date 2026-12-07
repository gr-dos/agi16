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

/* A text window's wait (NAGI): the keys already waiting are discarded,
   then keys are read until Enter (returns 1) or Esc (0); others are
   ignored, and do not reach v19 or the controllers. With /keys, the
   script's reply lines for this cycle are the keys; if they run out,
   it is a usage error, since nothing else could answer. */
int input_wait_reply(void);

/* show.pri.screen's wait (the AGI Specs: until a key is pressed): the
   keys already waiting are discarded, then any one key ends it, and
   reaches neither v19 nor the controllers. With /keys, the script's
   next reply line for this cycle is the key, any key; none is a usage
   error. */
void input_wait_key(void);

/* The same, for a window that closes by itself when wait timer ticks
   have passed since start (v21): returns when they have, or at Enter or
   Esc. With /keys, a window with no reply waits the time out. */
void input_wait_reply_until(unsigned long start, unsigned long wait);

/* Acts on one key as INT 16h gives it: AH scan code, AL ASCII code */
void input_key(unsigned ax);

#endif

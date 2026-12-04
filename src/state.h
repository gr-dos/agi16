/*
 * state.h - the interpreter's variables, flags and strings
 * (docs/ARCHITECTURE.md, "state")
 */

#ifndef AGI16_STATE_H
#define AGI16_STATE_H

#define VARS     256
#define FLAGS    256
#define STRINGS  24
#define STR_LEN  40

/* Special variables and flags (the AGI Specs) */
#define V_ROOM       0          /* the current room */
#define V_PREV_ROOM  1          /* the room before it */
#define V_DELAY      10         /* the cycle delay, in 1/20 s */
#define F_NEW_ROOM   5          /* set by new.room, for one cycle */

extern unsigned char vars[VARS];
extern unsigned char flags[FLAGS];      /* 0 or 1 */
extern char strings[STRINGS][STR_LEN];

#endif

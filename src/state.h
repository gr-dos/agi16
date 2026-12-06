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
#define V_EDGE       2          /* the edge ego last met: 1 top ... 4 left */
#define V_OBJ        4          /* the other object that met an edge */
#define V_OBJ_EDGE   5          /* and the edge */
#define V_EGO_DIR    6          /* ego's direction, 0-8 */
#define V_DELAY      10         /* the cycle delay, in 1/20 s */
#define V_KEY        19         /* the key pressed this cycle */
#define V_WINDOW_TIMER 21       /* a window's time open, in 1/2 s */
#define V_EGO_VIEW   16         /* ego's view, set by new.room */
#define F_EGO_WATER  0          /* ego is wholly on water */
#define F_EGO_HIDDEN 1          /* none of ego's cel was drawn */
#define F_EGO_SIGNAL 3          /* ego is on a signal line */
#define F_SOUND      9          /* sound is on: set at start (NAGI) */
#define F_NEW_ROOM   5          /* set by new.room, for one cycle */
#define F_PRINT_MODE 15         /* the next window stays open, unwaited */

extern unsigned char vars[VARS];
extern unsigned char flags[FLAGS];      /* 0 or 1 */
extern char strings[STRINGS][STR_LEN];

#endif

/*
 * text.h - message windows and the quit prompt (docs/ARCHITECTURE.md,
 * "Text windows")
 */

#ifndef AGI16_TEXT_H
#define AGI16_TEXT_H

/* The longest text after % substitutions; more is cut off (enough to
   be "too verbose" whatever the width) */
#define TEXT_MAX 1024

/* print: msg (from logic lnum, for %m) in a message window, then, as
   f15 and v21 say, either left open, closed after v21 half-seconds, or
   closed when Enter or Esc is pressed. Returns 1 for Enter (or no
   wait), 0 for Esc. */
int text_print(const char *msg, unsigned lnum);

/* quit(0): the prompt; returns 1 if the player chose to quit. */
int text_quit_prompt(void);

/* draw.pic, before it changes the buffer, and show.pic: with a window
   up, they keep what the screen shows under it right (text.c) */
void text_draw_pic(void);
void text_show_pic(void);

/* Closes the open window, if any: the packed buffer is blitted back
   over it. */
void text_close(void);

#endif

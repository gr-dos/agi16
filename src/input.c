/*
 * input.c - the keyboard (input.h)
 *
 * Keys come from BIOS INT 16h (src/kbd.asm), polled, so INT 9 is left
 * alone. What a key does follows NAGI's event handling (src/ui/events.c,
 * controller.c and cmd_input.c at revision 12665a3e4e6a, read as a
 * behavioural reference, LICENSE-PROVENANCE.md), marked "(NAGI)", to be
 * confirmed against 2.936:
 *
 * - an arrow key (or the keypad's, or Home, End, PgUp, PgDn) is a
 *   direction, 1 up to 8 up-left, clockwise. It sets v6, ego's
 *   direction, unless ego already has that direction, when it sets 0:
 *   pressing a key starts ego, and pressing it again stops it. The
 *   keypad's 5 always stops.
 * - any other key has a code: its ASCII code, or if that is 0 (or E0h)
 *   its scan code times 256. A code that set.key mapped sets that controller
 *   for the cycle; any other sets v19 (the key pressed).
 * - 0000h is Ctrl-Break: agi16 stops with status 4, the machine
 *   restored, as from INT 23h (err_break, src/error.c).
 */

#include <stddef.h>

#include "agi16.h"
#include "debug.h"
#include "input.h"
#include "obj.h"
#include "state.h"
#include "timer.h"

/* src/kbd.asm */
int __cdecl kbd_ready(void);
unsigned __cdecl kbd_get(void);

/* set.key's map: up to 50 keys, in the order mapped; a key code of 0
   ends it (NAGI) */
static struct {
    unsigned key;
    unsigned char c;
} keymap[CONTROLLERS];

static unsigned char controllers[CONTROLLERS];

/* The directions of the BIOS scan codes 47h-51h: Home, Up, PgUp, (keypad
   -), Left, (keypad 5: stop), Right, (keypad +), End, Down, PgDn. 0xFF:
   not a direction. */
static const unsigned char scan_dir[11] = {
    8, 1, 2, 0xFF, 7, 0, 3, 0xFF, 6, 5, 4
};

void input_cycle_start(void)
{
    input_new_room();
    vars[V_KEY] = 0;
}

void input_new_room(void)
{
    unsigned i;

    for (i = 0; i < CONTROLLERS; i++)
        controllers[i] = 0;
}

void input_set_key(unsigned ascii, unsigned scan, unsigned c)
{
    unsigned i;

    for (i = 0; i < CONTROLLERS; i++)
        if (keymap[i].key == 0) {
            keymap[i].key = ascii | (scan << 8);
            keymap[i].c = (unsigned char)c;
            return;
        }
    /* the map is full: ignored (NAGI) */
}

int input_controller(unsigned c)
{
    return controllers[c];
}

void input_key(unsigned ax)
{
    unsigned char al = (unsigned char)ax, ah = (unsigned char)(ax >> 8);
    unsigned key, i;

    if (ax == 0)
        err_break();
    /* A key with no ASCII code (0, or E0h for the enhanced keyboard's
       separate keys) may be a direction */
    if ((al == 0 || al == 0xE0) && ah >= 0x47 && ah <= 0x51
        && scan_dir[ah - 0x47] != 0xFF) {
        unsigned char d = scan_dir[ah - 0x47];

        /* toggled against ego's direction as the object has it, not
           v6 (NAGI); they differ only until the cycle copies one to the
           other, so two presses in one cycle both start */
        vars[V_EGO_DIR] = (unsigned char)(d == obj_ego_dir() ? 0 : d);
        return;
    }
    key = (al != 0 && al != 0xE0) ? al : (unsigned)ah << 8;
    for (i = 0; i < CONTROLLERS && keymap[i].key != 0; i++)
        if (keymap[i].key == key) {
            controllers[keymap[i].c] = 1;
            return;
        }
    vars[V_KEY] = (unsigned char)key;
}

void input_poll(void)
{
    unsigned ax;

    if (debug_keys_path != NULL) {
        /* the script's keys; the keyboard's for Ctrl-Break alone */
        while (kbd_ready())
            if (kbd_get() == 0)
                err_break();
        while (debug_keys_next(&ax))
            input_key(ax);
        return;
    }
    while (kbd_ready())
        input_key(kbd_get());
}

/* A key for a waiting window: 1 Enter, 0 Esc, -1 another; Ctrl-Break
   stops agi16 */
static int reply(unsigned ax)
{
    if (ax == 0)
        err_break();
    if ((ax & 0xFF) == 0x0D)
        return 1;
    if ((ax & 0xFF) == 0x1B)
        return 0;
    return -1;
}

/* The real keyboard under /keys: Ctrl-Break alone */
static void drain(void)
{
    while (kbd_ready())
        if (kbd_get() == 0)
            err_break();
}

int input_wait_reply(void)
{
    unsigned ax;
    int r;

    if (debug_keys_path != NULL) {
        for (;;) {
            drain();
            if (!debug_reply_next(&ax))
                debug_no_reply("a window waits for Enter or Esc");
            if ((r = reply(ax)) >= 0)
                return r;
        }
    }
    while (kbd_ready())                 /* the keys already waiting */
        if (kbd_get() == 0)
            err_break();
    for (;;)
        if (kbd_ready() && (r = reply(kbd_get())) >= 0)
            return r;
}

void input_wait_key(void)
{
    unsigned ax;

    if (debug_keys_path != NULL) {
        drain();
        if (!debug_reply_next(&ax))
            debug_no_reply("show.pri.screen waits for a key");
        if (ax == 0)
            err_break();
        return;
    }
    while (kbd_ready())                 /* the keys already waiting */
        if (kbd_get() == 0)
            err_break();
    while (!kbd_ready())
        ;
    if (kbd_get() == 0)
        err_break();
}

void input_wait_reply_until(unsigned long start, unsigned long wait)
{
    unsigned ax;

    while (timer_ticks() - start < wait) {
        if (debug_keys_path != NULL) {
            drain();
            if (debug_reply_next(&ax) && reply(ax) >= 0)
                return;
        } else if (kbd_ready() && reply(kbd_get()) >= 0) {
            return;
        }
    }
}

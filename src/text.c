/*
 * text.c - message windows (text.h)
 *
 * The behaviour follows NAGI (src/ui/msg.c, src/ui/events.c,
 * src/sys/gfx.c and src/base.c at revision 12665a3e4e6a, read as a
 * behavioural reference, LICENSE-PROVENANCE.md), marked "(NAGI)", and
 * Questive's observations of 2.936 (docs/agi-backend.md, "Message
 * text" and "Leaving a game"), all to be confirmed against 2.936:
 *
 * - The text is built first: "\" makes the next character literal, and
 *   %vN (%vN|P: zero-padded to P digits), %mN (message N of this
 *   logic) and %gN (of logic 0) are replaced; %sN, %oN and %wN (the
 *   strings, inventory names and parsed words agi16 does not have yet)
 *   by nothing; any other %X by nothing. Substituted text is built the
 *   same way. 2.936 then formats the result a second time, printf
 *   style, printing values from its stack for %s, %d, %u, %x and %c
 *   (Questive's table); agi16 does not, and shows them as they are, as
 *   ScummVM does. A trailing % or \ ends the text (2.936 reads past
 *   it). Substitutions nest at most 8 deep, and the text stops at
 *   TEXT_MAX characters (agi16's limits; 2.936's are unknown).
 * - It is wrapped to 30 columns: a line that fills breaks at its last
 *   space, which becomes the line's end, or at the width if it has none;
 *   a literal character never breaks; a line exactly as wide as the
 *   width breaks even at the end of the text (NAGI). A line feed
 *   forgets the last space; NAGI keeps it, and would then break an
 *   earlier line with its count gone negative (agi16's choice, to be
 *   confirmed). Over 19 lines, the text becomes "Message too verbose:"
 *   with the message's first 20 characters, built again (NAGI).
 * - The window is centred in the game area: the box is the text and 5
 *   pixels around it, white, with a red line 1 pixel inside its edge;
 *   the text is black on white (NAGI).
 * - It waits for Enter (1) or Esc (0), other keys ignored, after
 *   discarding the keys already waiting; with v21 set, it waits v21
 *   half-seconds or until Enter or Esc, answers 1 and clears v21; with
 *   f15 set, it does not wait or close, answers 1 and clears f15 (NAGI).
 * - A window is drawn only to the screen; while one is left up (f15),
 *   blits are clipped around it (gfx_window), and closing it blits the
 *   packed buffer back over it.
 */

#include <string.h>

#include "agi16.h"
#include "gfx.h"
#include "input.h"
#include "logic.h"
#include "state.h"
#include "text.h"
#include "timer.h"

#define WIDTH      30           /* print's wrap width */
#define LINES_MAX  19           /* more lines: "too verbose" */
#define DEPTH_MAX  8            /* substitutions within substitutions */
#define ROW_MIN    (GFX_TOP / 8)        /* the game area's first text row */
#define HEIGHT     20           /* the rows a window is centred in */

static char text[TEXT_MAX];
static unsigned char literal[TEXT_MAX / 8];
static unsigned ntext;

/* The wrapped text: lines ended by '\n' */
static char wrapped[TEXT_MAX + LINES_MAX + 2];
static unsigned lines, widest;

static int shown;                       /* a window is on the screen */

static void put(char c, int lit)
{
    if (ntext == TEXT_MAX)
        return;
    if (lit)
        literal[ntext / 8] |= (unsigned char)(1 << (ntext % 8));
    else
        literal[ntext / 8] &= (unsigned char)~(1 << (ntext % 8));
    text[ntext++] = c;
}

static int is_literal(unsigned i)
{
    return literal[i / 8] >> (i % 8) & 1;
}

static const char *digits(const char *s, unsigned *n)
{
    unsigned v = 0;

    while (*s >= '0' && *s <= '9') {
        v = v * 10 + (unsigned)(*s - '0');
        if (v > 9999)
            v = 9999;
        s++;
    }
    *n = v;
    return s;
}

static void build(const char *s, unsigned lnum, unsigned depth)
{
    while (*s != '\0') {
        unsigned n;

        if (*s == '\\') {
            if (*++s == '\0')
                return;
            put(*s++, 1);
        } else if (*s == '%') {
            char k = *++s;

            if (k == '\0')
                return;
            s++;
            switch (k) {
            case 'v': {
                char num[12];
                unsigned pad = 0, len, i;

                s = digits(s, &n);
                if (*s == '|')
                    s = digits(s + 1, &pad);
                if (pad > 10)
                    pad = 10;
                num[11] = '\0';
                i = 11;
                n = vars[n & 0xFF];
                do {
                    num[--i] = (char)('0' + n % 10);
                    n /= 10;
                } while (n != 0);
                for (len = 11 - i; len < pad; len++)
                    num[--i] = '0';
                build(num + i, lnum, depth);
                break;
            }
            case 'm':
            case 'g': {
                unsigned from = k == 'g' ? 0 : lnum;
                const char *m;

                s = digits(s, &n);
                m = logic_message(from, n);
                if (m != NULL && depth < DEPTH_MAX)
                    build(m, from, depth + 1);
                break;
            }
            case 's':
            case 'o':
            case 'w':
                s = digits(s, &n);
                break;
            default:
                break;
            }
        } else {
            put(*s++, 0);
        }
    }
}

/* Wraps text[] at width into wrapped[]; sets lines and widest (NAGI) */
static void wrap(unsigned width)
{
    unsigned i = 0, n = 0, count = 0, last = 0;
    int have_last = 0;

    lines = widest = 0;
#define NEW_LINE() do { lines++; if (count > widest) widest = count; \
                        count = 0; } while (0)
    while (i < ntext && lines <= LINES_MAX) {
        while (count < width) {
            char c;

            if (i == ntext)
                goto done;
            c = text[i];
            if (is_literal(i)) {
                wrapped[n++] = c;
                count++;
            } else if (c == '\n') {
                wrapped[n++] = '\n';
                NEW_LINE();
                have_last = 0;
            } else {
                if (c == ' ') {
                    last = n;
                    have_last = 1;
                }
                wrapped[n++] = c;
                count++;
            }
            i++;
        }
        if (!have_last) {
            wrapped[n++] = '\n';
            NEW_LINE();
        } else {
            /* the line ends at its last space, which becomes the line
               feed; what follows starts the next line */
            unsigned after = n - last - 1;

            count -= after + 1;
            NEW_LINE();
            wrapped[last] = '\n';
            count = after;
            have_last = 0;
        }
    }
done:
    NEW_LINE();
#undef NEW_LINE
    wrapped[n] = '\0';
}

static void lay_out(const char *msg, unsigned lnum)
{
    ntext = 0;
    build(msg, lnum, 0);
    wrap(WIDTH);
    if (lines > LINES_MAX) {
        static const char head[] = "Message too verbose:\n\n\"";
        static const char tail[] = "...\"\n\nPress ESC to continue.";
        char err[sizeof head + 20 + sizeof tail];
        unsigned k;

        strcpy(err, head);
        for (k = 0; k < 20 && msg[k] != '\0'; k++)
            err[sizeof head - 1 + k] = msg[k];
        strcpy(err + sizeof head - 1 + k, tail);
        ntext = 0;
        build(err, lnum, 0);
        wrap(WIDTH);
    }
}

/* The window's box, in game-area pixels, inclusive, before clipping */
static int box_l, box_t, box_r, box_b;

static void draw(void)
{
    unsigned row = (unsigned)((((int)HEIGHT - (int)lines - 1) >> 1) + 1
                              + ROW_MIN);
    unsigned col = (GFX_COLS - widest) / 2, r;
    const char *p = wrapped;

    if (shown)
        text_close();
    /* the box, from the text's cells (NAGI) */
    box_l = (int)col * 4 - 5;
    box_r = box_l + (int)widest * 4 + 9;
    box_b = (int)(row + lines - ROW_MIN) * 8 + 4;
    box_t = box_b - (int)lines * 8 - 9;
    shown = 1;
    if (!(machine_changed & MC_VIDEO))
        return;                         /* /nogfx: nothing to draw */
    gfx_flush();                        /* the screen as the buffer is */
    gfx_window(box_l, box_t, box_r, box_b);
    gfx_box(box_l, box_t, box_r, box_b, 15);
    gfx_box(box_l + 1, box_b - 1, box_r - 1, box_b - 1, 4);
    gfx_box(box_l + 1, box_t + 1, box_r - 1, box_t + 1, 4);
    gfx_box(box_r - 1, box_t + 2, box_r - 1, box_b - 2, 4);
    gfx_box(box_l + 1, box_t + 2, box_l + 1, box_b - 2, 4);
    for (r = 0; r < lines && *p != '\0'; r++) {
        char line[GFX_COLS + 1];
        unsigned k = 0;

        while (*p != '\0' && *p != '\n') {
            if (k < GFX_COLS)
                line[k++] = *p;
            p++;
        }
        if (*p == '\n')
            p++;
        line[k] = '\0';
        gfx_text(col, row + r, line, 0, 15);
    }
}

void text_close(void)
{
    if (!shown)
        return;
    shown = 0;
    gfx_window_clear();
    gfx_dirty_box(box_l, box_t, box_r, box_b);
    gfx_flush();
}

static int message_box(const char *msg, unsigned lnum)
{
    int answer = 1;

    lay_out(msg, lnum);
    draw();
    if (flags[F_PRINT_MODE]) {
        flags[F_PRINT_MODE] = 0;
        return 1;                       /* left up, unwaited (NAGI) */
    }
    if (vars[V_WINDOW_TIMER] == 0) {
        answer = input_wait_reply();
    } else {
        unsigned long start = timer_ticks(),
            wait = (unsigned long)vars[V_WINDOW_TIMER] * (TIMER_HZ / 2);

        input_wait_reply_until(start, wait);
        vars[V_WINDOW_TIMER] = 0;
    }
    text_close();
    return answer;
}

int text_print(const char *msg, unsigned lnum)
{
    return message_box(msg, lnum);
}

int text_quit_prompt(void)
{
    return message_box("Press ENTER to quit.\nPress ESC to keep playing.",
                       0);
}

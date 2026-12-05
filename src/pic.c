/*
 * pic.c - pictures (pic.h)
 *
 * The format and the commands are the AGI Specs' (chapter 7, "Picture
 * Resources"). Where the Specs are silent or loose, the behaviour is
 * NAGI's (a behavioural reference, docs/LICENSE-PROVENANCE.md), each
 * point marked "(NAGI)" and to be confirmed against 2.936:
 *
 * - coordinates are clamped to 159 and 167 as they are read;
 * - a sloped line steps along its longer side, adding the shorter side
 *   to a counter that starts at half the longer side;
 * - a relative line's coordinates wrap at 8 bits, then are clamped;
 * - the pen is s + 1 pixels wide and 2s + 1 high for size s, placed
 *   s/2 pixels (in screen pixels, s) to the left of and s above the
 *   point, and kept inside the screen, except that at the right edge
 *   NAGI's arithmetic puts the last column at x 160, which agi16 clips;
 *   the splatter pattern is an 8-bit shift register seeded with the
 *   texture number, stepped for each pixel of the shape;
 * - the fill tests the visual screen for white when visual drawing is
 *   on, else the priority screen for red when priority drawing is on,
 *   and does nothing if the colour is the one it tests for.
 *
 * The fill is agi16's own: it fills exactly the 4-connected region of
 * fillable pixels around the point, with a fixed stack of pending spans.
 */

#include <string.h>

#include "agi16.h"
#include "gfx.h"
#include "pic.h"

#define MAX_X 159
#define MAX_Y 167
#define WHITE 15
#define RED   4

unsigned pic_spans_peak;
unsigned pic_span_limit = PIC_SPANS;

static void pic_error(unsigned num, unsigned off)
{
    err_begin();
    err_str("picture ");
    err_uint(num);
    err_str(", offset ");
    err_hex(off, 4);
    err_str(": ");
}

/* The pen mode bit (F9) that makes FA's groups three bytes */
#define PEN_SPLATTER 0x20

void pic_scan(unsigned num, const unsigned char *res, unsigned len)
{
    unsigned pos = 0, start, n;
    unsigned char pen = 0;              /* as pic_draw starts */

    while (pos < len) {
        unsigned char c = res[pos];

        if (c == 0xFF)
            return;                     /* bytes after the end: unused */
        if (c < 0xF0) {
            pic_error(num, pos);
            err_str("a command was expected, not ");
            err_hex(c, 2);
            err_end(EXIT_DATA);
        }
        if (c > 0xFA) {
            pic_error(num, pos);
            err_str("unknown command ");
            err_hex(c, 2);
            err_end(EXIT_DATA);
        }
        start = pos++;
        if (c == 0xF0 || c == 0xF2 || c == 0xF9) {
            if (pos >= len || res[pos] >= 0xF0) {
                pic_error(num, start);
                err_str("command ");
                err_hex(c, 2);
                err_str(" has no argument");
                err_end(EXIT_DATA);
            }
            if (c == 0xF9)
                pen = res[pos];
            pos++;
            continue;
        }
        if (c == 0xF1 || c == 0xF3)
            continue;
        /* F4-F8 and FA: their argument bytes, in whole groups. A corner
           or a relative line starts with a point and goes on a byte at a
           time; a line or a fill is points; FA is points, or texture and
           point with a splattering pen. */
        while (pos < len && res[pos] < 0xF0)
            pos++;
        n = pos - start - 1;
        if ((c == 0xF4 || c == 0xF5 || c == 0xF7) && n == 1) {
            pic_error(num, start);
            err_str("command ");
            err_hex(c, 2);
            err_str(" has an incomplete first point");
            err_end(EXIT_DATA);
        }
        if ((c == 0xF6 || c == 0xF8 || (c == 0xFA && !(pen & PEN_SPLATTER)))
            && n % 2 != 0) {
            pic_error(num, start);
            err_str("command ");
            err_hex(c, 2);
            err_str(" ends with an incomplete point");
            err_end(EXIT_DATA);
        }
        if (c == 0xFA && (pen & PEN_SPLATTER) && n % 3 != 0) {
            pic_error(num, start);
            err_str("command FA ends with an incomplete texture and point");
            err_end(EXIT_DATA);
        }
    }
    pic_error(num, len);
    err_str("no end (FF) within the resource");
    err_end(EXIT_DATA);
}

/* The drawing state */
static const unsigned char *code;
static unsigned char colour;            /* priority << 4 | visual */
static unsigned char enabled;           /* 0F: visual on; F0: priority on */
static unsigned char pen;               /* F9's byte */
static unsigned char cx, cy;            /* the current point */

static void plot(unsigned x, unsigned y)
{
    unsigned char __far *p = gfx_buf + gfx_row[y] + x;

    *p = (unsigned char)((*p & ~enabled) | (colour & enabled));
}

/* Reads a coordinate into *v, clamped to max (NAGI). Returns 0 at a
   command byte, leaving code on it. */
static int coord(unsigned char *v, unsigned char max)
{
    if (*code >= 0xF0)
        return 0;
    *v = *code++;
    if (*v > max)
        *v = max;
    return 1;
}

static int point(unsigned char *x, unsigned char *y)
{
    return coord(x, MAX_X) && coord(y, MAX_Y);
}

/* A line from the current point to (x, y), which becomes the current
   point. The current point itself is not plotted again. */
static void line_to(unsigned char x, unsigned char y)
{
    unsigned char px = cx, py = cy;

    if (py == y || px == x) {
        /* straight: every pixel from one end to the other */
        unsigned a, b, i;

        if (py == y) {
            a = px < x ? px : x;
            b = px < x ? x : px;
            for (i = a; i <= b; i++)
                plot(i, y);
        } else {
            a = py < y ? py : y;
            b = py < y ? y : py;
            for (i = a; i <= b; i++)
                plot(x, i);
        }
    } else {
        int sx = x > px ? 1 : -1, sy = y > py ? 1 : -1;
        unsigned dx = x > px ? x - px : px - x;
        unsigned dy = y > py ? y - py : py - y;
        unsigned major = dx >= dy ? dx : dy;
        unsigned xc = dx >= dy ? 0 : dy / 2;
        unsigned yc = dx >= dy ? dx / 2 : 0;
        unsigned n;

        for (n = major; n > 0; n--) {
            yc += dy;
            if (yc >= major) {
                yc -= major;
                py = (unsigned char)(py + sy);
            }
            xc += dx;
            if (xc >= major) {
                xc -= major;
                px = (unsigned char)(px + sx);
            }
            plot(px, py);
        }
    }
    cx = x;
    cy = y;
}

/* F4 and F5: from the first point, lines alternately along y and x */
static void corner(int y_first)
{
    unsigned char v;

    if (!point(&cx, &cy))
        return;
    plot(cx, cy);
    if (y_first)
        goto along_y;
    for (;;) {
        if (!coord(&v, MAX_X))
            return;
        line_to(v, cy);
    along_y:
        if (!coord(&v, MAX_Y))
            return;
        line_to(cx, v);
    }
}

/* F6: a point, then lines to each point after it */
static void absolute_line(void)
{
    unsigned char x, y;

    if (!point(&cx, &cy))
        return;
    plot(cx, cy);
    while (point(&x, &y))
        line_to(x, y);
}

/* F7: a point, then displacements, a byte each: bit 7 the sign and
   bits 6-4 the size of x's, bit 3 the sign and bits 2-0 the size of y's */
static void relative_line(void)
{
    if (!point(&cx, &cy))
        return;
    plot(cx, cy);
    while (*code < 0xF0) {
        unsigned char d = *code++;
        unsigned char x = (unsigned char)(d & 0x80 ? cx - (d >> 4 & 7)
                                                   : cx + (d >> 4 & 7));
        unsigned char y = (unsigned char)(d & 0x08 ? cy - (d & 7)
                                                   : cy + (d & 7));

        if (x > MAX_X)                  /* wrapped or past the edge (NAGI) */
            x = MAX_X;
        if (y > MAX_Y)
            y = MAX_Y;
        line_to(x, y);
    }
}

/* The fill. A pending span is a run of row y, x0 to x1, to be searched
   for fillable pixels, found from the row in direction -dy. */
static struct span {
    unsigned char y, x0, x1;
    signed char dy;
} spans[PIC_SPANS];
static unsigned nspans;
static unsigned fill_num, fill_off;
static unsigned char fmask, ftarget;

static void push(int y, unsigned x0, unsigned x1, int dy)
{
    if (y < 0 || y > MAX_Y)
        return;
    if (nspans == pic_span_limit) {
        pic_error(fill_num, fill_off);
        err_str("the fill's span stack (");
        err_uint(pic_span_limit);
        err_str(" entries) is full");
        err_end(EXIT_DATA);
    }
    spans[nspans].y = (unsigned char)y;
    spans[nspans].x0 = (unsigned char)x0;
    spans[nspans].x1 = (unsigned char)x1;
    spans[nspans].dy = (signed char)dy;
    if (++nspans > pic_spans_peak)
        pic_spans_peak = nspans;
}

#define FILLABLE(row, x) (((row)[x] & fmask) == ftarget)

/* Fills the run through x on row y and returns its ends. */
static void fill_run(unsigned y, unsigned x, unsigned *l, unsigned *r)
{
    unsigned char __far *row = gfx_buf + gfx_row[y];
    unsigned a = x, b = x;

    while (a > 0 && FILLABLE(row, a - 1))
        a--;
    while (b < MAX_X && FILLABLE(row, b + 1))
        b++;
    for (x = a; x <= b; x++)
        row[x] = (unsigned char)((row[x] & ~enabled) | (colour & enabled));
    *l = a;
    *r = b;
}

static void fill(unsigned char x, unsigned char y)
{
    unsigned l, r;

    if (enabled & 0x0F) {
        fmask = 0x0F;
        ftarget = WHITE;
    } else if (enabled & 0xF0) {
        fmask = 0xF0;
        ftarget = RED << 4;
    } else {
        return;                         /* nothing to draw */
    }
    if ((colour & fmask) == ftarget)
        return;                         /* it would never end */
    if (!FILLABLE(gfx_buf + gfx_row[y], x))
        return;
    nspans = 0;
    fill_run(y, x, &l, &r);
    push(y - 1, l, r, -1);
    push(y + 1, l, r, 1);
    while (nspans > 0) {
        struct span s = spans[--nspans];
        const unsigned char __far *row = gfx_buf + gfx_row[s.y];
        unsigned i = s.x0;

        while (i <= s.x1) {
            if (!FILLABLE(row, i)) {
                i++;
                continue;
            }
            fill_run(s.y, i, &l, &r);
            push(s.y + s.dy, l, r, s.dy);
            /* where the run reaches past its parent, look back too */
            if (l + 1 < s.x0)
                push(s.y - s.dy, l, s.x0 - 2, -s.dy);
            if (r > s.x1 + 1)
                push(s.y - s.dy, s.x1 + 2, r, -s.dy);
            i = r + 2;
        }
    }
}

/* F8: fill from each point */
static void fill_points(void)
{
    unsigned char x, y;

    while (point(&x, &y))
        fill(x, y);
}

/* The circle pens: for size s, 2s + 1 rows of s + 1 pixels, bit 7 the
   leftmost. Derived from NAGI's circle_data (src/picture/pic_render.c,
   revision 12665a3e4e6a), which holds each row in screen pixels: these
   are its bits 15, 13, 11 ..., one for each AGI pixel, and size 5 leaves
   out the unused 12th row. That data is used under NAGI's notice:

   Copyright (c) 2001, 2001, 2002 Nick Sonneveld

   All rights reserved.

   Permission is hereby granted, free of charge, to any person obtaining a
   copy of this software and associated documentation files (the
   "Software"), to deal in the Software without restriction, including
   without limitation the rights to use, copy, modify, merge, publish,
   distribute, and/or sell copies of the Software, and to permit persons
   to whom the Software is furnished to do so, provided that the above
   copyright notice(s) and this permission notice appear in all copies of
   the Software and that both the above copyright notice(s) and this
   permission notice appear in supporting documentation.

   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS
   OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
   MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT
   OF THIRD PARTY RIGHTS. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR
   HOLDERS INCLUDED IN THIS NOTICE BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL
   INDIRECT OR CONSEQUENTIAL DAMAGES, OR ANY DAMAGES WHATSOEVER RESULTING
   FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT,
   NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION
   WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

   Except as contained in this notice, the name of a copyright holder
   shall not be used in advertising or otherwise to promote the sale, use
   or other dealings in this Software without prior written authorization
   of the copyright holder.

   (Also in LICENSE-NAGI and docs/LICENSE-PROVENANCE.md.) */
static const unsigned char circles[64] = {
    0x80,
    0xC0, 0xC0, 0xC0,
    0x40, 0xE0, 0xE0, 0xE0, 0x40,
    0x60, 0x60, 0xF0, 0xF0, 0xF0, 0x60, 0x60,
    0x20, 0x70, 0xF8, 0xF8, 0xF8, 0xF8, 0xF8, 0x70, 0x20,
    0x30, 0x78, 0x78, 0x78, 0xFC, 0xFC, 0xFC, 0x78, 0x78, 0x78, 0x30,
    0x38, 0x7C, 0x7C, 0x7C, 0xFE, 0xFE, 0xFE, 0xFE, 0xFE, 0x7C, 0x7C,
    0x7C, 0x38,
    0x18, 0x3C, 0x7E, 0x7E, 0x7E, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x7E,
    0x7E, 0x7E, 0x3C, 0x18
};
static const unsigned char circle_at[8] = { 0, 1, 4, 9, 16, 25, 36, 49 };

#define PEN_RECT     0x10

static void pen_at(unsigned char px, unsigned char py, unsigned char texture)
{
    unsigned s = pen & 7, row, col;
    int x = 2 * px - (int)s, y = (int)py - (int)s;
    unsigned char t = (unsigned char)(texture | 1);
    const unsigned char *shape = circles + circle_at[s];

    if (x < 0)
        x = 0;
    if (x > 2 * (MAX_X + 1) - 2 * (int)s)
        x = 2 * (MAX_X + 1) - 2 * (int)s;
    x /= 2;
    if (y < 0)
        y = 0;
    if (y > MAX_Y - 2 * (int)s)
        y = MAX_Y - 2 * (int)s;
    for (row = 0; row <= 2 * s; row++) {
        for (col = 0; col <= s; col++) {
            if (!(pen & PEN_RECT) && !(shape[row] & (0x80 >> col)))
                continue;
            if (pen & PEN_SPLATTER) {
                unsigned char out = (unsigned char)(t & 1);

                t >>= 1;
                if (out)
                    t ^= 0xB8;
                if ((t & 3) != 2)
                    continue;
            }
            if (x + col > MAX_X)
                continue;               /* NAGI's last column at the right
                                           edge would be x 160 */
            plot(x + col, y + row);
        }
    }
}

/* FA: points, each preceded by a texture number with a splattering pen */
static void plot_pen(void)
{
    for (;;) {
        unsigned char texture = 0, x, y;

        if (pen & PEN_SPLATTER) {
            if (*code >= 0xF0)
                return;
            texture = *code++;
        }
        if (!point(&x, &y))
            return;
        pen_at(x, y, texture);
    }
}

void pic_draw(unsigned num, const unsigned char *res)
{
    memset(gfx_buf, RED << 4 | WHITE, GFX_W * GFX_H);
    code = res;
    colour = RED << 4 | WHITE;
    enabled = 0;
    pen = 0;
    cx = cy = 0;
    fill_num = num;
    for (;;) {
        unsigned char c = *code++;

        fill_off = (unsigned)(code - res - 1);
        switch (c) {
        case 0xF0:
            colour = (unsigned char)((colour & 0xF0) | (*code++ & 15));
            enabled |= 0x0F;
            break;
        case 0xF1:
            enabled &= 0xF0;
            break;
        case 0xF2:
            colour = (unsigned char)((colour & 0x0F) | (*code++ << 4));
            enabled |= 0xF0;
            break;
        case 0xF3:
            enabled &= 0x0F;
            break;
        case 0xF4:
            corner(1);
            break;
        case 0xF5:
            corner(0);
            break;
        case 0xF6:
            absolute_line();
            break;
        case 0xF7:
            relative_line();
            break;
        case 0xF8:
            fill_points();
            break;
        case 0xF9:
            pen = *code++;
            break;
        case 0xFA:
            plot_pen();
            break;
        default:                        /* FF: pic_scan allows no other */
            return;
        }
    }
}

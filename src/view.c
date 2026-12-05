/*
 * view.c - view resources (view.h)
 */

#include <string.h>

#include "agi16.h"
#include "gfx.h"
#include "view.h"

const unsigned char view_band[168] = {
#define R4  4,4,4,4,4,4,4,4,4,4,4,4
#define R(n) n,n,n,n,n,n,n,n,n,n,n,n
    R4, R4, R4, R4, R(5), R(6), R(7), R(8), R(9), R(10), R(11), R(12),
    R(13), R(14)
#undef R
#undef R4
};

static unsigned scan_num;

static void view_fail(unsigned off, const char *what, unsigned n)
{
    err_begin();
    err_str("view ");
    err_uint(scan_num);
    err_str(", offset ");
    err_hex(off, 4);
    err_str(": ");
    err_str(what);
    if (n != 0xFFFFu)
        err_uint(n);
    err_end(EXIT_DATA);
}

void view_scan(unsigned num, const unsigned char *res, unsigned len)
{
    unsigned loops, l, c;

    scan_num = num;
    if (len < 5)
        view_fail(0, "the header is cut off", 0xFFFFu);
    loops = res[2];
    if (loops == 0)
        view_fail(2, "no loops", 0xFFFFu);
    if (5 + 2 * loops > len)
        view_fail(5, "the loop table is cut off", 0xFFFFu);
    for (l = 0; l < loops; l++) {
        unsigned lo = VIEW_W16(res + 5 + 2 * l), cels;

        if (lo >= len)
            view_fail(5 + 2 * l, "loop offset past the end, loop ", l);
        if (lo < 5 + 2 * loops)
            view_fail(5 + 2 * l, "loop offset into the header, loop ", l);
        cels = res[lo];
        if (cels == 0)
            view_fail(lo, "no cels in loop ", l);
        if ((unsigned long)lo + 1 + 2 * cels > len)
            view_fail(lo, "the cel table is cut off, loop ", l);
        for (c = 0; c < cels; c++) {
            unsigned rel = VIEW_W16(res + lo + 1 + 2 * c);
            unsigned long co = (unsigned long)lo + rel;
            unsigned p, w, h, row;

            if (rel < 1 + 2 * cels)
                view_fail(lo + 1 + 2 * c,
                          "cel offset into its loop's table, cel ", c);
            if (co + 3 > len)
                view_fail(lo + 1 + 2 * c, "cel offset past the end, cel ",
                          c);
            p = (unsigned)co;
            w = res[p];
            h = res[p + 1];
            if (w < 1 || w > 160)
                view_fail(p, "cel width not 1-160: ", w);
            if (h < 1 || h > 168)
                view_fail(p + 1, "cel height not 1-168: ", h);
            if ((res[p + 2] & 0x80) && ((res[p + 2] >> 4) & 7) >= loops)
                view_fail(p + 2, "mirrored from a loop the view lacks: ",
                          (res[p + 2] >> 4) & 7);
            p += 3;
            for (row = 0; row < h; row++) {
                unsigned n = 0;

                for (;;) {
                    if (p >= len)
                        view_fail(p, "a cel row has no end (00), row ",
                                  row);
                    if (res[p] == 0)
                        break;
                    n += res[p] & 15;
                    if (n > w)
                        view_fail(p, "a cel row is wider than the cel, row ",
                                  row);
                    p++;
                }
                p++;
            }
        }
    }
}

/* One decoded row of a cel (ARCHITECTURE.md, "Workspace") */
static unsigned char row[GFX_W];

int view_draw(const unsigned char *cel, int mirror, int x, int y,
              unsigned char pri)
{
    unsigned w = CEL_W(cel), h = CEL_H(cel), r, i;
    unsigned char t = cel[2] & 15, vp = (unsigned char)(pri << 4);
    const unsigned char *p = cel + 3;
    int top = y - (int)h + 1, drawn = 0;

    for (r = 0; r < h; r++) {
        unsigned char __far *buf;
        unsigned char b;
        unsigned n = 0;
        int ry = top + (int)r;

        memset(row, t, w);
        while ((b = *p++) != 0) {
            unsigned k = b & 15;

            while (k-- != 0)
                row[n++] = (unsigned char)(b >> 4);
        }
        if (ry < 0 || ry >= GFX_H)
            continue;
        buf = gfx_buf + gfx_row[ry];
        for (i = 0; i < w; i++) {
            int px = x + (int)i;
            unsigned char c = mirror ? row[w - 1 - i] : row[i], bp, out;

            if (c == t || px < 0 || px >= GFX_W)
                continue;
            bp = (unsigned char)(buf[px] & 0xF0);
            if (bp <= 0x20) {
                /* A control line (0-2) has no priority of its own: the
                   first value below it in the column that is not one
                   decides, and the control value stays (NAGI). */
                const unsigned char __far *q = buf + px;
                unsigned char ch = 0;
                int qy = ry;

                while (qy < GFX_H - 1 && ch <= 0x20) {
                    q += GFX_W;
                    qy++;
                    ch = (unsigned char)(*q & 0xF0);
                }
                if (ch > vp)
                    continue;
                out = bp;
            } else if (bp > vp) {
                continue;
            } else {
                out = vp;
            }
            buf[px] = (unsigned char)(out | c);
            drawn = 1;
        }
    }
    return drawn;
}

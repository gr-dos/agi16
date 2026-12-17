/*
 * gfx_ega.c - the display on EGA and VGA, mode 0Dh (gfx.h)
 *
 * Mode 0Dh is 320x200 in 16 colours, 4 planes of 8,000 bytes at A000h,
 * 40 bytes a line, bit 7 the leftmost pixel. Each AGI pixel is two
 * screen pixels, so one byte of a plane holds 4 AGI pixels. AGI's 16
 * colours are the EGA's 16 in the BIOS's default palette for the mode,
 * so the colour map is the identity. The blitter selects a plane with the
 * Sequencer's map mask and writes in write mode 0 with the Graphics
 * Controller as the BIOS leaves it (no set/reset, bit mask FFh).
 */

#include <stdlib.h>
#include <string.h>
#include <dos.h>
#include <libc16.h>

#include "agi16.h"
#include "dosio.h"
#include "gfx.h"
#include "heap.h"
#include "video.h"

#define MODE_EGA    0x0D
#define SEQ         0x3C4       /* index 2: map mask */
#define GC          0x3CE       /* index 4: read map select */
#define PLANE_BYTES 8000
#define LINE_BYTES  40

/* Video memory, volatile: a read may be needed only for its effect on
   the EGA's latches (gfx_box), so none may be left out or reordered */
#define VMEM(off) ((volatile unsigned char __far *)MK_FP(0xA000, (off)))
/* plain, for the blit and the capture, which only write each byte once,
   or only read it, with no latch effect wanted */
#define VMEM_W(off) ((unsigned char __far *)MK_FP(0xA000, (off)))

unsigned char __far *gfx_buf;
const char *gfx_capture_path;

static int saved_mode;
static const unsigned char __far *font_lo, __far *font_hi;

unsigned gfx_row[GFX_H];

/* Two AGI pixels' colours (a in the high nibble, b in the low) to the
   4 screen pixels they become in plane p: plane_lo[p] has them in the
   low nibble, the leftmost pixel in bit 3, and plane_hi[p] in the high
   nibble, so that a plane's byte is one OR of the two (no shifts, which
   cost the 8086 4 cycles a bit). */
static unsigned char plane_hi[4][256], plane_lo[4][256];

/* A row's pair indices, worked out once for all four planes */
static unsigned char pairs[GFX_W / 2];

/* show.pri.screen: the blit shows the priority nibble, not the visual */
static unsigned char show_pri;

static struct rect {
    unsigned char x0, y0, x1, y1;       /* x1 and y1 exclusive */
} rects[GFX_RECTS];
static unsigned nrects;
static int all_dirty;

/* The open text window, x0 and x1 multiples of 4; none if x0 == x1 */
static struct rect window;

/* Clips inclusive corners to the game area; 0 if nothing is left */
static int clip(int *l, int *t, int *r, int *b)
{
    if (*l < 0)
        *l = 0;
    if (*t < 0)
        *t = 0;
    if (*r > GFX_W - 1)
        *r = GFX_W - 1;
    if (*b > GFX_H - 1)
        *b = GFX_H - 1;
    return *l <= *r && *t <= *b;
}

static void build_table(void)
{
    unsigned i, p;

    for (i = 0; i < 256; i++) {
        unsigned a = i >> 4, b = i & 15;

        for (p = 0; p < 4; p++) {
            unsigned nib = 0;

            if (a >> p & 1)
                nib |= 0xC;
            if (b >> p & 1)
                nib |= 0x3;
            plane_lo[p][i] = (unsigned char)nib;
            plane_hi[p][i] = (unsigned char)(nib << 4);
        }
    }
}

void gfx_install(void)
{
    if (machine_changed & MC_VIDEO)
        return;
    machine_guard();                    /* before anything changes */
    gfx_alloc();
    build_table();
    saved_mode = vid_get_mode();
    machine_changed |= MC_VIDEO;
    vid_set_mode(MODE_EGA);
    font_lo = vid_font(3);
    font_hi = vid_font(4);
    nrects = 0;
    all_dirty = 0;
}

void gfx_alloc(void)
{
    unsigned y;

    for (y = 0; y < GFX_H; y++)
        gfx_row[y] = y * GFX_W;
    if (gfx_buf == NULL) {
        gfx_buf = res_alloc(GFX_H * GFX_W, "the screen buffer", -1);
        memset(gfx_buf, 0, GFX_H * GFX_W);
    }
}

void gfx_restore(void)
{
    if (machine_changed & MC_VIDEO) {
        vid_set_mode(saved_mode);
        machine_changed &= ~MC_VIDEO;
    }
}

void gfx_dirty_all(void)
{
    all_dirty = 1;
    nrects = 0;
}

void gfx_dirty_clear(void)
{
    nrects = 0;
    all_dirty = 0;
}

void gfx_dirty(unsigned x, unsigned y, unsigned w, unsigned h)
{
    struct rect r;
    unsigned i;

    if (w == 0 || h == 0 || x >= GFX_W || y >= GFX_H || all_dirty)
        return;
    r.x0 = (unsigned char)(x & ~3u);
    r.y0 = (unsigned char)y;
    r.x1 = (unsigned char)(((w > GFX_W - x ? GFX_W : x + w) + 3) & ~3u);
    r.y1 = (unsigned char)(h > GFX_H - y ? GFX_H : y + h);
    for (i = 0; i < nrects; ) {
        struct rect *o = &rects[i];

        if (r.x0 < o->x1 && o->x0 < r.x1 && r.y0 < o->y1 && o->y0 < r.y1) {
            if (o->x0 < r.x0) r.x0 = o->x0;
            if (o->y0 < r.y0) r.y0 = o->y0;
            if (o->x1 > r.x1) r.x1 = o->x1;
            if (o->y1 > r.y1) r.y1 = o->y1;
            rects[i] = rects[--nrects];
            i = 0;                      /* the union may overlap others */
        } else {
            i++;
        }
    }
    if (nrects == GFX_RECTS)
        gfx_dirty_all();
    else
        rects[nrects++] = r;
}

/* Copies a rectangle whose x0 and x1 are multiples of 4, one plane at a
   time. */
static void blit(unsigned x0, unsigned y0, unsigned x1, unsigned y1)
{
    unsigned n = (x1 - x0) / 2, p, y, i;

    for (y = y0; y < y1; y++) {
        const unsigned char __far *s = gfx_buf + gfx_row[y] + x0;
        unsigned off = (GFX_TOP + y) * LINE_BYTES + x0 / 4;

        if (show_pri)
            for (i = 0; i < n; i++, s += 2)
                pairs[i] = (unsigned char)((s[0] & 0xF0) | (s[1] >> 4));
        else
            for (i = 0; i < n; i++, s += 2)
                pairs[i] = (unsigned char)((s[0] << 4 & 0xF0) |
                                           (s[1] & 0x0F));
        for (p = 0; p < 4; p++) {
            const unsigned char *hi = plane_hi[p], *lo = plane_lo[p];
            unsigned char __far *d = VMEM_W(off);

            vid_outw(SEQ, (0x100u << p) | 2);
            for (i = 0; i < n; i += 2)
                *d++ = (unsigned char)(hi[pairs[i]] | lo[pairs[i + 1]]);
        }
    }
    vid_outw(SEQ, 0x0F02);              /* all planes, as the BIOS sets */
}

/* blit, leaving the open window alone */
static void blit_around(unsigned x0, unsigned y0, unsigned x1, unsigned y1)
{
    const struct rect *w = &window;
    unsigned top, bot;

    if (w->x0 == w->x1 || x1 <= w->x0 || x0 >= w->x1 || y1 <= w->y0
        || y0 >= w->y1) {
        blit(x0, y0, x1, y1);
        return;
    }
    top = y0 > w->y0 ? y0 : w->y0;
    bot = y1 < w->y1 ? y1 : w->y1;
    if (y0 < top)
        blit(x0, y0, x1, top);
    if (bot < y1)
        blit(x0, bot, x1, y1);
    if (x0 < w->x0)
        blit(x0, top, w->x0, bot);
    if (w->x1 < x1)
        blit(w->x1, top, x1, bot);
}

/* Where gfx_box puts the byte it reads to load the latches: Watcom
   drops a volatile read whose value is unused ("(void)*d"), but not a
   store to a volatile object (checked in the disassembly) */
static volatile unsigned char latch_sink;

/* With the Graphics Controller's set/reset, one write puts the colour in
   all four planes, and its bit mask keeps the pixels outside the box: a
   partial byte is read first, to load the latches the masked bits come
   from; a whole byte is just written. */
void gfx_box(int l, int t, int r, int b, unsigned char colour)
{
    unsigned y, i, first, last;
    unsigned char lmask, rmask;

    if (!(machine_changed & MC_VIDEO) || !clip(&l, &t, &r, &b))
        return;
    first = (unsigned)l * 2 / 8;
    last = ((unsigned)r * 2 + 1) / 8;
    lmask = (unsigned char)(0xFF >> ((unsigned)l * 2 % 8));
    rmask = (unsigned char)(0xFF << (7 - ((unsigned)r * 2 + 1) % 8));
    if (first == last)
        lmask = rmask = (unsigned char)(lmask & rmask);
    vid_outw(GC, (unsigned)colour << 8);        /* set/reset: the colour */
    vid_outw(GC, 0x0F01);                       /* for all four planes */
    for (y = (unsigned)t; y <= (unsigned)b; y++) {
        volatile unsigned char __far *d =
            VMEM((GFX_TOP + y) * LINE_BYTES + first);

        vid_outw(GC, ((unsigned)lmask << 8) | 8);
        latch_sink = *d;                /* loads the latches */
        *d = 0xFF;
        if (first == last)
            continue;
        vid_outw(GC, 0xFF08);
        for (i = first + 1, d++; i < last; i++, d++)
            *d = 0xFF;
        vid_outw(GC, ((unsigned)rmask << 8) | 8);
        latch_sink = *d;
        *d = 0xFF;
    }
    vid_outw(GC, 0xFF08);                       /* as the BIOS sets */
    vid_outw(GC, 0x0001);
    vid_outw(GC, 0x0000);
}

/* The bytes of the saved area: plane by plane, row by row, from the
   byte holding pixel l to the one holding pixel r */
static int save_area(int *l, int *t, int *r, int *b, unsigned *first,
                     unsigned *n)
{
    if (!(machine_changed & MC_VIDEO) || !clip(l, t, r, b))
        return 0;
    *first = (unsigned)*l / 4;
    *n = (unsigned)*r / 4 - *first + 1;
    return 1;
}

unsigned gfx_save_size(int l, int t, int r, int b)
{
    unsigned first, n;

    if (!save_area(&l, &t, &r, &b, &first, &n))
        return 0;
    return 4 * (unsigned)(b - t + 1) * n;
}

void gfx_save(int l, int t, int r, int b, unsigned char __far *buf)
{
    unsigned first, n, p, y, i;

    if (!save_area(&l, &t, &r, &b, &first, &n))
        return;
    for (p = 0; p < 4; p++) {
        vid_outw(GC, (p << 8) | 4);
        for (y = (unsigned)t; y <= (unsigned)b; y++) {
            volatile unsigned char __far *s =
                VMEM((GFX_TOP + y) * LINE_BYTES + first);

            for (i = 0; i < n; i++)
                *buf++ = s[i];
        }
    }
    vid_outw(GC, 0x0004);
}

void gfx_save_buffer(int l, int t, int r, int b, unsigned char __far *buf)
{
    unsigned first, n, p, y, i;

    if (!save_area(&l, &t, &r, &b, &first, &n))
        return;
    for (p = 0; p < 4; p++)
        for (y = (unsigned)t; y <= (unsigned)b; y++) {
            const unsigned char __far *s = gfx_buf + gfx_row[y] + first * 4;

            for (i = 0; i < n; i++, s += 4)
                *buf++ = (unsigned char)
                    (plane_hi[p][(s[0] << 4 & 0xF0) | (s[1] & 0x0F)]
                     | plane_lo[p][(s[2] << 4 & 0xF0) | (s[3] & 0x0F)]);
        }
}

void gfx_put_back(int l, int t, int r, int b,
                  const unsigned char __far *buf)
{
    unsigned first, n, p, y, i;

    if (!save_area(&l, &t, &r, &b, &first, &n))
        return;
    for (p = 0; p < 4; p++) {
        vid_outw(SEQ, (0x100u << p) | 2);
        for (y = (unsigned)t; y <= (unsigned)b; y++) {
            volatile unsigned char __far *d =
                VMEM((GFX_TOP + y) * LINE_BYTES + first);

            for (i = 0; i < n; i++)
                d[i] = *buf++;
        }
    }
    vid_outw(SEQ, 0x0F02);
}

void gfx_window(int l, int t, int r, int b)
{
    if (!clip(&l, &t, &r, &b)) {
        window.x0 = window.x1 = 0;
        return;
    }
    window.x0 = (unsigned char)(l & ~3);
    window.x1 = (unsigned char)((r + 4) & ~3);
    window.y0 = (unsigned char)t;
    window.y1 = (unsigned char)(b + 1);
}

void gfx_window_clear(void)
{
    window.x0 = window.x1 = 0;
}

void gfx_dirty_box(int l, int t, int r, int b)
{
    if (clip(&l, &t, &r, &b))
        gfx_dirty((unsigned)l, (unsigned)t, (unsigned)(r - l + 1),
                  (unsigned)(b - t + 1));
}

void gfx_flush(void)
{
    unsigned i;

    if (!(machine_changed & MC_VIDEO)) {        /* /nogfx */
        nrects = 0;
        all_dirty = 0;
        return;
    }
    if (all_dirty)
        blit_around(0, 0, GFX_W, GFX_H);
    else
        for (i = 0; i < nrects; i++)
            blit_around(rects[i].x0, rects[i].y0, rects[i].x1, rects[i].y1);
    nrects = 0;
    all_dirty = 0;
}

void gfx_show_priority(int on)
{
    show_pri = (unsigned char)(on != 0);
    gfx_dirty_all();
    gfx_flush();
}

/* Where gfx_keep puts the game area: past mode 0Dh's 8,000 bytes a
   plane, on page 1, which no EGA lacks (64 KB is 16 KB a plane), and is
   never displayed */
#define KEEP_OFF    0x2000
#define AREA_OFF    (GFX_TOP * LINE_BYTES)
#define AREA_BYTES  (GFX_H * LINE_BYTES)

/* Copies n bytes of all four planes within video memory through the
   latches (write mode 1): each read loads them, each write stores them */
static void latch_copy(unsigned dst, unsigned src, unsigned n)
{
    volatile unsigned char __far *s = VMEM(src), *d = VMEM(dst);

    vid_outw(GC, 0x0105);               /* write mode 1 */
    while (n-- != 0) {
        latch_sink = *s++;
        *d++ = 0;                       /* the value is not used */
    }
    vid_outw(GC, 0x0005);               /* write mode 0, as the BIOS sets */
}

void gfx_keep(void)
{
    if (machine_changed & MC_VIDEO)
        latch_copy(KEEP_OFF, AREA_OFF, AREA_BYTES);
}

void gfx_put_kept(void)
{
    show_pri = 0;
    nrects = 0;
    all_dirty = 0;
    if (machine_changed & MC_VIDEO)
        latch_copy(AREA_OFF, KEEP_OFF, AREA_BYTES);
}

void gfx_text(unsigned col, unsigned row, const char *s,
              unsigned char fg, unsigned char bg)
{
    unsigned p, r;

    if (row >= GFX_ROWS)
        return;
    for (; *s != '\0' && col < GFX_COLS; s++, col++) {
        unsigned char c = (unsigned char)*s;
        const unsigned char __far *g =
            c < 0x80 ? font_lo + c * 8 : font_hi + (c - 0x80) * 8;

        for (p = 0; p < 4; p++) {
            unsigned char on = (unsigned char)(fg >> p & 1 ? 0xFF : 0);
            unsigned char off = (unsigned char)(bg >> p & 1 ? 0xFF : 0);

            vid_outw(SEQ, (0x100u << p) | 2);
            for (r = 0; r < 8; r++)
                *VMEM((row * 8 + r) * LINE_BYTES + col) =
                    (unsigned char)((g[r] & on) | (~g[r] & off));
        }
    }
    vid_outw(SEQ, 0x0F02);
}

/* The header: "AGI16CAP", the format (1), the width and height in
   pixels, the BIOS mode and the number of planes, little-endian; then
   each plane's 8,000 bytes, plane 0 first. */
static const unsigned char cap_header[16] = {
    'A', 'G', 'I', '1', '6', 'C', 'A', 'P',
    1, 0, 0x40, 0x01, 0xC8, 0x00, MODE_EGA, 4
};

/* Writes n bytes from adapter memory (video memory, or the ROM font)
   through a buffer in conventional memory: DOS may hand a whole-sector
   write's buffer to the disk controller's DMA, which cannot be relied on
   to read the EGA's planes or an adapter's ROM. */
static void write_staged(int h, const unsigned char __far *src, unsigned n,
                         const char *path)
{
    static unsigned char chunk[400];

    while (n > 0) {
        unsigned k = n < sizeof chunk ? n : sizeof chunk;

        _fmemcpy(chunk, src, k);
        dosio_write(h, chunk, k, path);
        src += k;
        n -= k;
    }
}

void gfx_capture(const char *path)
{
    int h = dosio_create(path);
    unsigned p, off;

    dosio_write(h, cap_header, sizeof cap_header, path);
    for (p = 0; p < 4; p++) {
        for (off = 0; off < PLANE_BYTES; off += 400) {
            /* read plane p, chosen again for each piece in case anything
               used the Graphics Controller while DOS was writing */
            vid_outw(GC, (p << 8) | 4);
            write_staged(h, VMEM_W(off), 400, path);
        }
    }
    vid_outw(GC, 0x0004);               /* read plane 0, as the BIOS sets */
    dosio_close(h, path);
}

/* /gfxtest (docs/ARCHITECTURE.md, "Framebuffer captures"): the patterns
   and rectangles below are repeated in scripts/check-captures, which
   expands them into planes independently and compares. */

static unsigned char pattern_a(unsigned x, unsigned y)
{
    return (unsigned char)((((x >> 2) + (y >> 3)) & 15) |
                           (((x + y) & 15) << 4));
}

static unsigned char pattern_b(unsigned x, unsigned y)
{
    return (unsigned char)(((x ^ y) & 15) | 0xF0);
}

static void fill(unsigned char (*pat)(unsigned, unsigned))
{
    unsigned x, y;

    for (y = 0; y < GFX_H; y++)
        for (x = 0; x < GFX_W; x++)
            gfx_buf[y * GFX_W + x] = pat(x, y);
}

static void name(char *buf, const char *prefix, const char *suffix)
{
    strcpy(buf, prefix);
    strcat(buf, suffix);
}

void gfx_test(const char *prefix)
{
    char path[16];
    int h;
    unsigned i;

    gfx_install();
    /* 1: pattern A everywhere; then pattern B in the buffer, but only
       five rectangles redrawn: two that overlap once widened (merged),
       one clipped at the corner, a single pixel, a full-width line */
    fill(pattern_a);
    gfx_dirty_all();
    gfx_flush();
    fill(pattern_b);
    gfx_dirty(5, 7, 3, 10);
    gfx_dirty(6, 12, 20, 2);
    gfx_dirty(157, 160, 10, 20);
    gfx_dirty(81, 100, 1, 1);
    gfx_dirty(0, 140, 160, 1);
    gfx_flush();
    gfx_text(0, 22, "AGI16 text row 22 0123456789", 15, 4);
    gfx_text(36, 24, "Hi\x80\xff" "clipped", 14, 0);
    name(path, prefix, "1.CAP");
    gfx_capture(path);
    /* 2: pattern A in the buffer, 8 separate rectangles redrawn */
    fill(pattern_a);
    for (i = 0; i < 8; i++)
        gfx_dirty(i * 16 + 1, i * 16, 2, 3);
    gfx_flush();
    name(path, prefix, "2.CAP");
    gfx_capture(path);
    /* 3: a ninth: the whole area is redrawn */
    for (i = 0; i < 9; i++)
        gfx_dirty(i * 16 + 1, i * 16, 2, 3);
    gfx_flush();
    name(path, prefix, "3.CAP");
    gfx_capture(path);
    /* the ROM font the text used, for the expansion on the host */
    name(path, prefix, ".FNT");
    h = dosio_create(path);
    write_staged(h, font_lo, 1024, path);
    write_staged(h, font_hi, 1024, path);
    dosio_close(h, path);
    machine_restore();
    exit(EXIT_OK);
}

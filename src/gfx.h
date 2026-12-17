/*
 * gfx.h - the display: the packed buffer, dirty rectangles, blitting,
 * text and captures (docs/ARCHITECTURE.md, "Compositing and buffer
 * ownership"; docs/HARDWARE.md, "Graphics")
 *
 * The interface does not depend on the adapter. src/gfx_ega.c is the
 * EGA/VGA implementation (mode 0Dh); a CGA one would provide the same
 * functions.
 */

#ifndef AGI16_GFX_H
#define AGI16_GFX_H

#define GFX_W      160          /* the logical screens, in AGI pixels */
#define GFX_H      168
#define GFX_TOP    0            /* the game area's first screen line:
                                   2.936's, with no configure.screen
                                   (docs/OBSERVATIONS.md, "The
                                   screen") */
#define GFX_COLS   40           /* the text grid, 8x8 cells */
#define GFX_ROWS   25
#define GFX_RECTS  8            /* more dirty rectangles: redraw it all */

/* The packed buffer: one byte per AGI pixel, row by row; the low nibble
   the visual colour, the high nibble the priority screen's value. From
   the heap (26,880 bytes), allocated by gfx_install and never freed. */
extern unsigned char __far *gfx_buf;

/* y * GFX_W for each row: an 8086 multiply costs over 100 cycles. */
extern unsigned gfx_row[GFX_H];

/* Allocates the packed buffer (cleared) if it is not yet, before
   anything changes, so that running out of memory is reported in text
   mode. Also for /nogfx, which draws pictures with no display. */
void gfx_alloc(void);

/* Calls gfx_alloc, records the mode in use, then sets mode 0Dh, setting
   MC_VIDEO in machine_changed first. Call after timer_install (docs/HARDWARE.md,
   "Installation and restoration"). */
void gfx_install(void);

/* Puts back the mode gfx_install found, if MC_VIDEO is set, and clears
   it. A BIOS call only, no DOS call. Called by machine_restore(). */
void gfx_restore(void);

/* Marks a rectangle of the game area (AGI pixels) as changed. It is
   clipped to the game area and widened to multiples of 4 pixels in x
   (one EGA byte per plane); a rectangle that overlaps one already
   recorded is merged with it (their bounding box), again until it
   overlaps none; beyond GFX_RECTS, the whole area is redrawn. */
void gfx_dirty(unsigned x, unsigned y, unsigned w, unsigned h);
void gfx_dirty_all(void);

/* Forgets the dirty rectangles without copying them: what they cover is
   no longer to reach the screen (draw.pic, until show.pic). */
void gfx_dirty_clear(void);

/* Copies the dirty rectangles from the packed buffer to the screen; with
   no display (/nogfx), only forgets them. */
void gfx_flush(void);

/* show.pri.screen: on, the whole game area is redrawn showing each
   pixel's priority (priority n as colour n) instead of its colour, and
   so is every later flush; off, it is redrawn as it is. With no display
   (/nogfx), the dirty rectangles are only forgotten. Like every flush,
   it leaves an open text window alone: a window that stays open (f15)
   stays on the screen over the priority screen, agi16's behaviour until
   2.936's is observed. */
void gfx_show_priority(int on);

/* The game area as the screen shows it, kept in video memory that is
   never displayed (no heap), and put back: for show.pri.screen over a
   picture drawn but not shown, so that dismissing it shows the picture
   that was shown, not the buffer's. gfx_put_kept also ends
   gfx_show_priority and forgets the dirty rectangles, as draw.pic does.
   With no display, gfx_keep does nothing. */
void gfx_keep(void);
void gfx_put_kept(void);

/* Draws s in video memory only, in the ROM 8x8 font, from text cell
   (col, row), in colours fg on bg; characters past column 39 are not
   drawn. */
void gfx_text(unsigned col, unsigned row, const char *s,
              unsigned char fg, unsigned char bg);

/* Fills a rectangle of the game area on the screen only (video memory),
   in AGI pixels, corners inclusive, clipped to the game area: for text
   windows. */
void gfx_box(int l, int t, int r, int b, unsigned char colour);

/* An open text window (inclusive corners, clipped): until
   gfx_window_clear, gfx_flush leaves it alone, blitting the rest of
   each rectangle. It is widened to whole EGA bytes (4 AGI pixels), so
   up to 3 pixels beside it wait for its closing. */
void gfx_window(int l, int t, int r, int b);
void gfx_window_clear(void);

/* The screen under a text window (inclusive corners, clipped), whole
   EGA bytes, four planes: the bytes it takes (0 with nothing to keep,
   or no display); saving it from video memory, or making it from the
   packed buffer (as a blit would show it); and putting it back. */
unsigned gfx_save_size(int l, int t, int r, int b);
void gfx_save(int l, int t, int r, int b, unsigned char __far *buf);
void gfx_save_buffer(int l, int t, int r, int b, unsigned char __far *buf);
void gfx_put_back(int l, int t, int r, int b,
                  const unsigned char __far *buf);

/* gfx_dirty for a rectangle given by inclusive corners, which may lie
   partly outside the game area */
void gfx_dirty_box(int l, int t, int r, int b);

/* Writes a framebuffer capture of video memory to path
   (docs/ARCHITECTURE.md, "Framebuffer captures"). */
void gfx_capture(const char *path);

/* /capture:FILE: written at the end of the run, before the mode is
   restored; NULL for none. */
extern const char *gfx_capture_path;

/* /gfxtest:P: draws the test screens and writes P1.CAP, P2.CAP, P3.CAP
   and P.FNT (docs/ARCHITECTURE.md), then exits. */
void gfx_test(const char *prefix);

#endif

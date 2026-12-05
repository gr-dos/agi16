/*
 * view.h - view resources: the load-time check and cel drawing
 * (docs/ARCHITECTURE.md, "view"; the AGI Specs, "View resources")
 *
 * A view: byte 2 the number of loops, bytes 3-4 the description's offset
 * (not used), then a 16-bit offset for each loop. A loop: the number of
 * cels, then a 16-bit offset for each cel, from the loop's start. A cel:
 * its width, height, and a byte whose bit 7 marks it mirrored, bits 6-4
 * the loop it was drawn for, and bits 3-0 its transparent colour; then
 * each row as runs (colour in the high nibble, length in the low) ending
 * with 00. The pixels after a row's last run are transparent.
 */

#ifndef AGI16_VIEW_H
#define AGI16_VIEW_H

#define VIEW_W16(p) ((p)[0] | ((unsigned)(p)[1] << 8))

/* Accessors for a view that has passed view_scan */
#define VIEW_LOOPS(v)        ((v)[2])
#define VIEW_LOOP(v, l)      ((v) + VIEW_W16((v) + 5 + 2 * (l)))
#define VIEW_CELS(lp)        ((lp)[0])
#define VIEW_CEL(lp, c)      ((lp) + VIEW_W16((lp) + 1 + 2 * (c)))
#define CEL_W(cel)           ((cel)[0])
#define CEL_H(cel)           ((cel)[1])
/* A mirrored cel is drawn flipped in any loop but the one it was drawn
   for (docs/ARCHITECTURE.md, "Mirrored cels") */
#define CEL_MIRRORED(cel, loop) \
    (((cel)[2] & 0x80) != 0 && (((cel)[2] >> 4) & 7) != (loop))

/* Checks a view that res_load has loaded: at least one loop, each with
   at least one cel; every loop and cel offset, and each cel's 3-byte
   header, within the resource, a loop past the header and loop table,
   and a cel past its loop's cel table (loops and cels may be shared); each cel 1-160 wide and 1-168 high; each
   row's runs within the cel's width, and its 00 within the resource; a
   mirrored cel's loop one the view has. A failure is a data error. */
void view_scan(unsigned num, const unsigned char *res, unsigned len);

/* The priority band of each row of the game area: 4 above row 48, then
   5 to 14, 12 rows each (the AGI Specs, "Priority"). */
extern const unsigned char view_band[168];

/* Draws cel into the packed buffer with its left edge at x and its
   bottom row at y, at priority pri, flipped if mirror; anything outside
   the game area is clipped. A pixel is drawn unless it is the cel's
   transparent colour or the picture is in front of it there
   (docs/ARCHITECTURE.md, "Pixel rule"). Returns 1 if any pixel was
   drawn. */
int view_draw(const unsigned char *cel, int mirror, int x, int y,
              unsigned char pri);

#endif

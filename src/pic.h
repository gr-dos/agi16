/*
 * pic.h - pictures: the load-time check and drawing into the packed
 * buffer (docs/ARCHITECTURE.md; the AGI Specs, chapter 7, "Picture
 * Resources")
 */

#ifndef AGI16_PIC_H
#define AGI16_PIC_H

/* The fill's span stack, in entries of 4 bytes (docs/MEMORY.md). */
#define PIC_SPANS 1024

/* Checks a picture that res_load has loaded: it ends with FF within the
   resource; every command is one of F0-FA; F0, F2 and F9 have their
   argument byte (below F0); the other commands' arguments are whole
   groups: a corner (F4, F5) or relative line (F7) none or a whole first
   point, a line (F6) or fill (F8) whole points, a plot (FA) whole points
   or, after an F9 with the splatter bit, whole texture-and-point
   triples. A failure is a data error. */
void pic_scan(unsigned num, const unsigned char *res, unsigned len);

/* draw.pic: clears the packed buffer to white with priority 4, then
   draws picture num, which pic_scan has checked. A fill that needs more
   than PIC_SPANS pending spans is a data error. */
void pic_draw(unsigned num, const unsigned char *res);

/* /fault:spans:N: a smaller span stack, from 1 to PIC_SPANS entries. */
extern unsigned pic_span_limit;

/* The most fill spans pending at once since start-up (/stats). */
extern unsigned pic_spans_peak;

#endif

/*
 * video.h - display adapter access (src/video.asm, docs/HARDWARE.md)
 */

#ifndef AGI16_VIDEO_H
#define AGI16_VIDEO_H

int __cdecl vid_get_mode(void);
int __cdecl vid_has_ega(void);
void __cdecl vid_set_mode(int mode);
const unsigned char __far * __cdecl vid_font(int which);
void __cdecl vid_outw(unsigned port, unsigned value);

#endif

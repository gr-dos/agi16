; video.asm - display adapter detection, the BIOS mode and font, and
; VGA/EGA register writes (docs/HARDWARE.md).
;
; Large model (FARCODE): each routine is a far __cdecl function, so its
; name has a leading underscore and it returns with RETF. Registers follow
; libc16's docs/ABI.md: AX, BX, CX, DX and ES may change; SI, DI, BP, SS
; and DS are left alone here.

        .8086

ifndef __LARGE__
        .err    <agi16 is large model: assemble with -D__LARGE__>
endif

VIDEO_TEXT segment word public 'CODE'
        assume  cs:VIDEO_TEXT

        public  _vid_get_mode
        public  _vid_has_ega
        public  _vid_set_mode
        public  _vid_font
        public  _vid_outw

; int vid_get_mode(void);
; The current BIOS video mode (INT 10h function 0Fh), without the
; "don't clear" bit 7.
_vid_get_mode proc far
        push    bp
        mov     ah,0Fh
        int     10h
        pop     bp
        and     ax,007Fh
        retf
_vid_get_mode endp

; int vid_has_ega(void);
; Nonzero if an EGA or later adapter is installed. INT 10h function 12h,
; BL = 10h (return EGA information) leaves BL unchanged on a BIOS without
; EGA support, and returns the installed memory (0-3) in BL on an EGA.
_vid_has_ega proc far
        push    bp
        mov     ah,12h
        mov     bl,10h
        int     10h
        pop     bp
        xor     ax,ax
        cmp     bl,10h
        je      no_ega
        inc     ax
no_ega:
        retf
_vid_has_ega endp

; void vid_set_mode(int mode);
; Sets the BIOS video mode (INT 10h function 00h), clearing the screen.
; A BIOS call: allowed inside INT 24h, where machine_restore() may run.
_vid_set_mode proc far
        push    bp
        mov     bp,sp
        mov     al,[bp+6]
        xor     ah,ah
        int     10h
        pop     bp
        retf
_vid_set_mode endp

; const unsigned char __far *vid_font(int which);
; The address of a ROM font (INT 10h AX=1130h, EGA and later): which 3
; is the 8x8 font's characters 00h-7Fh, 4 its characters 80h-FFh. 8
; bytes a character, the top row first, bit 7 the leftmost pixel.
_vid_font proc far
        push    bp
        mov     bp,sp
        mov     bh,[bp+6]
        mov     ax,1130h
        push    es
        int     10h
        mov     ax,bp
        mov     dx,es
        pop     es
        pop     bp
        retf
_vid_font endp

; void vid_outw(unsigned port, unsigned value);
; OUT DX,AX: an index register and the next port's data register in one
; write (the low byte to port, the high byte to port + 1), as the EGA
; Sequencer (3C4h) and Graphics Controller (3CEh) take them.
_vid_outw proc far
        push    bp
        mov     bp,sp
        mov     dx,[bp+6]
        mov     ax,[bp+8]
        out     dx,ax
        pop     bp
        retf
_vid_outw endp

VIDEO_TEXT ends
        end

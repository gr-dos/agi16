; video.asm - display adapter detection (docs/HARDWARE.md).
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

VIDEO_TEXT ends
        end

; kbd.asm - the BIOS keyboard (INT 16h; docs/HARDWARE.md, "Input").
;
; Large model (FARCODE), far __cdecl routines as in video.asm. AX, BX,
; CX, DX and ES may change; SI, DI, BP, SS and DS are left alone.

        .8086

ifndef __LARGE__
        .err    <agi16 is large model: assemble with -D__LARGE__>
endif

KBD_TEXT segment word public 'CODE'
        assume  cs:KBD_TEXT

        public  _kbd_ready
        public  _kbd_get

; int kbd_ready(void);
; Nonzero if a key is waiting (INT 16h function 01h, which leaves it in
; the buffer and reports it with ZF clear).
_kbd_ready proc far
        push    bp
        mov     ah,01h
        int     16h
        pop     bp
        mov     ax,0
        jz      none
        inc     ax
none:
        retf
_kbd_ready endp

; unsigned kbd_get(void);
; The next key (INT 16h function 00h, waiting for one): AH the scan code,
; AL the ASCII code. 0000h is Ctrl-Break, which the BIOS stores in the
; buffer when it calls INT 1Bh.
_kbd_get proc far
        push    bp
        mov     ah,00h
        int     16h
        pop     bp
        retf
_kbd_get endp

KBD_TEXT ends
        end

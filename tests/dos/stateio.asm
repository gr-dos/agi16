; stateio.asm - port access for tests/dos/state.exe (docs/ARCHITECTURE.md,
; "Machine-state harness").
;
; Large model, as src/video.asm: far __cdecl routines; AX, BX, CX, DX
; and ES may change.

        .8086

ifndef __LARGE__
        .err    <state is large model: assemble with -D__LARGE__>
endif

STATEIO_TEXT segment word public 'CODE'
        assume  cs:STATEIO_TEXT

        public  _pit_read
        public  _pit_set
        public  _spk_get
        public  _spk_set
        public  _vid_set_mode

; unsigned pit_read(void);
; PIT channel 0's current count: latch it (control word 00h) and read
; the low and high bytes, with interrupts off so that nothing else
; touches the PIT in between.
_pit_read proc far
        pushf
        cli
        xor     al,al
        out     43h,al
        in      al,40h
        mov     ah,al
        in      al,40h
        popf
        xchg    al,ah
        retf
_pit_read endp

; void pit_set(unsigned reload);
; Channel 0, low then high byte, mode 3 (square wave), binary: control
; word 36h, as the BIOS sets it. A reload of 0 means 65,536.
_pit_set proc far
        push    bp
        mov     bp,sp
        mov     bx,[bp+6]
        pushf
        cli
        mov     al,36h
        out     43h,al
        mov     al,bl
        out     40h,al
        mov     al,bh
        out     40h,al
        popf
        pop     bp
        retf
_pit_set endp

; unsigned spk_get(void);
; The speaker bits of port 61h: bit 0 gates PIT channel 2, bit 1 drives
; the speaker.
_spk_get proc far
        in      al,61h
        and     ax,0003h
        retf
_spk_get endp

; void spk_set(unsigned bits);
; Sets port 61h's speaker bits to bits (0-3), keeping the others.
_spk_set proc far
        push    bp
        mov     bp,sp
        mov     bl,[bp+6]
        and     bl,03h
        in      al,61h
        and     al,0FCh
        or      al,bl
        out     61h,al
        pop     bp
        retf
_spk_set endp

; void vid_set_mode(unsigned mode);
; INT 10h function 00h.
_vid_set_mode proc far
        push    bp
        mov     bp,sp
        mov     al,[bp+6]
        xor     ah,ah
        int     10h
        pop     bp
        retf
_vid_set_mode endp

STATEIO_TEXT ends
        end

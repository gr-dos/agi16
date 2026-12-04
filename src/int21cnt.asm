; int21cnt.asm - count INT 21h calls, for the /int24test switch
; (docs/HARDWARE.md, "Critical errors": the INT 24h handler must make no
; DOS calls).
;
; Large model, as src/video.asm. The saved vector and the count live in
; this code segment, so the hook needs no DS.

        .8086

ifndef __LARGE__
        .err    <agi16 is large model: assemble with -D__LARGE__>
endif

INT21CNT_TEXT segment word public 'CODE'
        assume  cs:INT21CNT_TEXT

        public  _cnt21_start
        public  _cnt21_stop

old21   dd      0
count   dw      0

; The hook: count the call, then go on to DOS with every register and
; flag as the caller left them.
hook21:
        pushf
        inc     cs:count
        popf
        jmp     cs:old21

; void cnt21_start(void);
; Zeroes the count and hooks INT 21h.
_cnt21_start proc far
        mov     cs:count,0
        mov     ax,3521h
        int     21h
        mov     word ptr cs:old21,bx
        mov     word ptr cs:old21+2,es
        push    ds
        push    cs
        pop     ds
        mov     dx,offset hook21
        mov     ax,2521h
        int     21h
        pop     ds
        retf
_cnt21_start endp

; unsigned cnt21_stop(void);
; Restores INT 21h and returns the calls counted since cnt21_start,
; read before the call that restores the vector.
_cnt21_stop proc far
        push    cs:count
        push    ds
        lds     dx,cs:old21
        mov     ax,2521h
        int     21h
        pop     ds
        pop     ax
        retf
_cnt21_stop endp

INT21CNT_TEXT ends
        end

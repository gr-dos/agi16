; int8.asm - the INT 8 (IRQ 0) handler and PIT channel 0
; (docs/HARDWARE.md, "Timer interrupt contract").
;
; Large model, as src/video.asm: far __cdecl routines; AX, BX, CX, DX
; and ES may change. The handler's own data (the previous vector, DGROUP
; and the BIOS accumulator) is in this code segment; the tick counter,
; which C reads, is in DGROUP.

        .8086

ifndef __LARGE__
        .err    <agi16 is large model: assemble with -D__LARGE__>
endif

DGROUP  group   _DATA

_DATA   segment word public 'DATA'
        public  _tmr_count
_tmr_count dd   0               ; ticks at 60 Hz since tmr_hook
_DATA   ends

; The divisor for 60.001 Hz (1,193,182 / 19,886), and the BIOS rate's
; (65,536, written as 0).
DIVISOR equ     19886

TIMER_TEXT segment word public 'CODE'
        assume  cs:TIMER_TEXT

        public  _tmr_hook
        public  _tmr_unhook
        public  _tmr_pit
        public  _tmr_ticks

old8    dd      0               ; the previous INT 8 handler
dgroup_seg dw   0               ; DGROUP, for the handler's DS
bios_acc dw     0               ; PIT counts toward the next BIOS tick

; The handler. It counts the tick, then adds the divisor to a 16-bit
; accumulator of PIT counts; a carry means 65,536 counts, one BIOS tick,
; have passed, so it chains to the previous handler, which sends the EOI
; and keeps the BIOS time of day and the diskette motor timeout right.
; Otherwise it sends the EOI itself. One EOI per IRQ, no DOS or BIOS
; calls, 4 bytes of the interrupted stack (plus the 6 of the interrupt).
tmr_isr:
        push    ax
        push    ds
        mov     ds,cs:dgroup_seg
        assume  ds:DGROUP
        add     word ptr _tmr_count,1
        adc     word ptr _tmr_count+2,0
        add     cs:bios_acc,DIVISOR
        jc      chain
        mov     al,20h          ; non-specific EOI
        out     20h,al
        pop     ds
        pop     ax
        iret
chain:
        pop     ds
        pop     ax
        jmp     cs:old8
        assume  ds:nothing

; void tmr_hook(void);
; Saves the INT 8 vector and points it at the handler (INT 21h 35h and
; 25h). Zeroes the counters first.
_tmr_hook proc far
        push    ds
        mov     ax,DGROUP
        mov     cs:dgroup_seg,ax
        mov     cs:bios_acc,0
        mov     ds,ax
        assume  ds:DGROUP
        mov     word ptr _tmr_count,0
        mov     word ptr _tmr_count+2,0
        assume  ds:nothing
        mov     ax,3508h
        int     21h
        mov     word ptr cs:old8,bx
        mov     word ptr cs:old8+2,es
        push    cs
        pop     ds
        mov     dx,offset tmr_isr
        mov     ax,2508h
        int     21h
        pop     ds
        retf
_tmr_hook endp

; void tmr_unhook(void);
; Puts back the INT 8 vector tmr_hook saved.
_tmr_unhook proc far
        push    ds
        lds     dx,cs:old8
        mov     ax,2508h
        int     21h
        pop     ds
        retf
_tmr_unhook endp

; void tmr_pit(unsigned control, unsigned divisor);
; Programs PIT channel 0: the control word (34h: mode 2, rate generator,
; for agi16; 36h: mode 3, square wave, as the BIOS sets it), then the
; divisor's low and high bytes (0 means 65,536). Interrupts are off
; between the three writes.
_tmr_pit proc far
        push    bp
        mov     bp,sp
        mov     al,[bp+6]
        mov     bx,[bp+8]
        pushf
        cli
        out     43h,al
        mov     al,bl
        out     40h,al
        mov     al,bh
        out     40h,al
        popf
        pop     bp
        retf
_tmr_pit endp

; unsigned long tmr_ticks(void);
; The tick count, read with interrupts off so that both words belong to
; the same count (FLAGS saved and restored, not STI).
_tmr_ticks proc far
        push    ds
        mov     ax,DGROUP
        mov     ds,ax
        assume  ds:DGROUP
        pushf
        cli
        mov     ax,word ptr _tmr_count
        mov     dx,word ptr _tmr_count+2
        popf
        assume  ds:nothing
        pop     ds
        retf
_tmr_ticks endp

TIMER_TEXT ends
        end

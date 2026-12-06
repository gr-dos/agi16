; int8.asm - the INT 8 (IRQ 0) handler and PIT channel 0
; (docs/HARDWARE.md, "Timer interrupt contract").
;
; Large model, as src/video.asm: far __cdecl routines; AX, BX, CX, DX
; and ES may change. The handler's own data (the previous vector, DGROUP
; and the BIOS accumulator) is in this code segment; the tick counter,
; which C reads, is in DGROUP.
;
; Installing and removing change the INT 8 vector, PIT channel 0 and the
; caller's machine_changed bits in one section with interrupts off, so
; no IRQ 0 ever sees the vector and the PIT disagree, and the bits never
; lag the machine. The vector is read and written in the vector table
; itself, not through INT 21h 35h/25h, which need not keep interrupts
; off across the two calls. A pending IRQ 0 is taken when FLAGS are
; restored, by whichever handler is then in place, and counted at that
; handler's rate; with the count restarted by the PIT write, the BIOS
; clock can lose or gain at most one tick (55 ms) at each transition.

        .8086

ifndef __LARGE__
        .err    <agi16 is large model: assemble with -D__LARGE__>
endif

DGROUP  group   _DATA

_DATA   segment word public 'DATA'
        public  _tmr_count
_tmr_count dd   0               ; ticks at 60 Hz since tmr_hook

; The playback record shared with src/snd.c (docs/HARDWARE.md,
; "Playback ownership and synchronisation"). The main loop changes it
; only with interrupts off (snd_lock); the handler, which runs with them
; off, steps it on its own.
        public  _snd_note
        public  _snd_left
        public  _snd_inst
        public  _snd_done
_snd_note dd    0               ; the note playing (its first byte);
                                ; segment 0: nothing is playing
_snd_left dw    0               ; ticks left in it
_snd_inst dw    0               ; its playback's instance number
_snd_done dw    0               ; the instance of a playback that ended
                                ; on its own, for the main loop; 0: none
_DATA   ends

; Zero-length notes skipped in one tick at most; more wait for the next
; tick, so that a voice of thousands of them cannot hold the handler
ZERO_MAX equ    16

; The divisor for 60.001 Hz (1,193,182 / 19,886), and the BIOS rate's
; (65,536, written as 0).
DIVISOR equ     19886

; machine_changed's bits (src/agi16.h)
MC_INT8 equ     0001h
MC_PIT  equ     0002h

TIMER_TEXT segment word public 'CODE'
        assume  cs:TIMER_TEXT

        public  _tmr_install
        public  _tmr_remove
        public  _tmr_ticks
        public  _tmr_snapshot
        public  _tmr_prev
        public  _tmr_vector
        public  _tmr_handler
        public  _snd_lock
        public  _snd_unlock
        public  _snd_speaker
        public  _snd_speaker_off
        public  _snd_speaker_on

old8    dd      0               ; the previous INT 8 handler
dgroup_seg dw   0               ; DGROUP, for the handler's DS
bios_acc dw     0               ; PIT counts toward the next BIOS tick

; The handler. It counts the tick, steps the sound (snd_step) when a
; note's time is up, then adds the divisor to a 16-bit
; accumulator of PIT counts; a carry means 65,536 counts, one BIOS tick,
; have passed, so it chains to the previous handler, which sends the EOI
; and keeps the BIOS time of day and the diskette motor timeout right.
; Otherwise it sends the EOI itself. One EOI per IRQ, no DOS or BIOS
; calls. FLAGS as they were on entry (IF and TF clear, the interrupted
; code's condition flags) are saved first and restored before chaining,
; so the previous handler sees them unchanged. At most 18 bytes of the
; interrupted stack (FLAGS, AX, DS; snd_step's return address and BX,
; CX, DX, ES), besides the interrupt's own 6.
tmr_isr:
        pushf
        push    ax
        push    ds
        mov     ds,cs:dgroup_seg
        assume  ds:DGROUP
        add     word ptr _tmr_count,1
        adc     word ptr _tmr_count+2,0
        cmp     word ptr _snd_note+2,0
        je      no_snd
        dec     _snd_left
        jnz     no_snd
        call    snd_step
no_snd:
        assume  ds:nothing
        add     cs:bios_acc,DIVISOR
        jc      chain
        mov     al,20h          ; non-specific EOI
        out     20h,al
        pop     ds
        pop     ax
        popf
        iret
chain:
        pop     ds
        pop     ax
        popf
        jmp     cs:old8

; The sound's step, when the note playing has run its time: reads the
; next note of the voice (5 bytes: a 16-bit duration in ticks, the
; frequency divider's high 6 bits and low 4 bits, the attenuation in the
; low 4 bits; AGI Specs, NAGI). FFFF ends the voice: the speaker off,
; _snd_done set to the instance, the note pointer cleared. A duration of
; 0 is skipped (NAGI). Otherwise the speaker plays 111,860 / divider Hz:
; PIT channel 2 in mode 3 with divider x 32 / 3 (1,193,182 / 111,860 is
; 10.667), gated on by port 61h bits 0-1; full attenuation (15) or a
; divider of 0 turns it off for the note. The PC speaker cannot vary its
; volume, so any other attenuation plays at full. DS is DGROUP; AX is
; free; BX, CX, DX and ES are kept.
;
; Only BX moves, never ES: the whole resource lies in one segment
; (res_alloc's far blocks never cross one: heap.h), and snd_scan has
; checked that every note, and the FF FF that ends the voice, lies within
; the resource, so the step never reads past the FF FF.
snd_step proc near
        assume  ds:DGROUP
        push    bx
        push    cx
        push    dx
        push    es
        les     bx,_snd_note
        mov     cx,ZERO_MAX
step_next:
        add     bx,5
        mov     ax,es:[bx]
        cmp     ax,0FFFFh
        je      step_end
        or      ax,ax
        jnz     step_note
        loop    step_next
        mov     word ptr _snd_note,bx   ; still zero: on from here next tick,
        mov     _snd_left,1             ; silent meanwhile, since the note
        jmp     step_off                ; before has ended
step_note:
        mov     word ptr _snd_note,bx
        mov     _snd_left,ax
        mov     al,es:[bx+4]
        and     al,0Fh
        cmp     al,0Fh
        je      step_off                ; silence
        mov     al,es:[bx+2]
        and     ax,003Fh
        mov     cl,4
        shl     ax,cl
        mov     dl,es:[bx+3]
        and     dl,0Fh
        or      al,dl
        or      ax,ax
        jz      step_off                ; divider 0
        mov     cl,5
        shl     ax,cl                   ; at most 32,736
        xor     dx,dx
        mov     cx,3
        div     cx
        mov     cx,ax
        mov     al,0B6h                 ; channel 2, low then high, mode 3
        out     43h,al
        mov     al,cl
        out     42h,al
        mov     al,ch
        out     42h,al
        in      al,61h
        or      al,3
        out     61h,al
        jmp     step_done
step_end:
        mov     ax,_snd_inst
        mov     _snd_done,ax
        mov     word ptr _snd_note,0
        mov     word ptr _snd_note+2,0
step_off:
        in      al,61h
        and     al,0FCh
        out     61h,al
step_done:
        pop     es
        pop     dx
        pop     cx
        pop     bx
        ret
        assume  ds:nothing
snd_step endp

; unsigned snd_lock(void);
; FLAGS as they were, then interrupts off: the start of a critical
; section over the playback record.
_snd_lock proc far
        pushf
        pop     ax
        cli
        retf
_snd_lock endp

; void snd_unlock(unsigned flags);
; Restores the FLAGS snd_lock returned (POPF, not STI), so the caller's
; interrupt state is kept.
_snd_unlock proc far
        push    bp
        mov     bp,sp
        push    word ptr [bp+6]
        popf
        pop     bp
        retf
_snd_unlock endp

; unsigned snd_speaker(void);      port 61h bits 0-1 (3: sounding)
; void snd_speaker_off(void);      clears them. No DOS or BIOS call.
_snd_speaker proc far
        in      al,61h
        and     ax,3
        retf
_snd_speaker endp

_snd_speaker_off proc far
        in      al,61h
        and     al,0FCh
        out     61h,al
        retf
_snd_speaker_off endp

; void snd_speaker_on(void);       sets them, as another program might
;                                  leave them (/sndtest)
_snd_speaker_on proc far
        in      al,61h
        or      al,3
        out     61h,al
        retf
_snd_speaker_on endp

; void tmr_install(unsigned __far *changed);
; Points INT 8 at the handler and sets PIT channel 0 to mode 2 at
; 60.001 Hz, setting MC_INT8 and MC_PIT in *changed, all with interrupts
; off (FLAGS saved and restored). Does nothing if either bit is already
; set, or if the vector is already the handler: installing twice would
; save the handler as the previous one and chain to itself.
_tmr_install proc far
        push    bp
        mov     bp,sp
        push    ds
        les     bx,[bp+6]
        test    word ptr es:[bx],MC_INT8 or MC_PIT
        jnz     inst_done
        mov     ax,DGROUP
        mov     cs:dgroup_seg,ax
        mov     cs:bios_acc,0
        mov     ds,ax
        assume  ds:DGROUP
        mov     word ptr _tmr_count,0
        mov     word ptr _tmr_count+2,0
        assume  ds:nothing
        xor     ax,ax
        mov     ds,ax           ; the vector table
        pushf
        cli
        mov     ax,ds:[8*4]
        mov     dx,ds:[8*4+2]
        cmp     ax,offset tmr_isr
        jne     inst_new
        mov     cx,cs
        cmp     dx,cx
        je      inst_on         ; already ours
inst_new:
        mov     word ptr cs:old8,ax
        mov     word ptr cs:old8+2,dx
        mov     word ptr ds:[8*4],offset tmr_isr
        mov     ds:[8*4+2],cs
        or      word ptr es:[bx],MC_INT8
        mov     al,34h          ; channel 0, low then high byte, mode 2
        out     43h,al
        mov     al,DIVISOR and 0FFh
        out     40h,al
        mov     al,DIVISOR shr 8
        out     40h,al
        or      word ptr es:[bx],MC_PIT
inst_on:
        popf
inst_done:
        pop     ds
        pop     bp
        retf
_tmr_install endp

; void tmr_remove(unsigned __far *changed);
; Undoes what *changed records, in reverse order, with interrupts off
; (FLAGS saved and restored): PIT channel 0 back to mode 3 with a
; divisor of 65,536, as the BIOS sets it, then the previous INT 8
; vector; each bit is cleared as its step is undone. Makes no DOS or
; BIOS call, so the INT 24h handler may use it. Idempotent.
_tmr_remove proc far
        push    bp
        mov     bp,sp
        push    ds
        les     bx,[bp+6]
        xor     ax,ax
        mov     ds,ax           ; the vector table
        pushf
        cli
        test    word ptr es:[bx],MC_PIT
        jz      rem_vec
        mov     al,36h          ; channel 0, low then high byte, mode 3
        out     43h,al
        xor     al,al           ; 0: 65,536
        out     40h,al
        out     40h,al
        and     word ptr es:[bx],not MC_PIT
rem_vec:
        test    word ptr es:[bx],MC_INT8
        jz      rem_done
        mov     ax,word ptr cs:old8
        mov     dx,word ptr cs:old8+2
        mov     ds:[8*4],ax
        mov     ds:[8*4+2],dx
        and     word ptr es:[bx],not MC_INT8
rem_done:
        popf
        pop     ds
        pop     bp
        retf
_tmr_remove endp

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

; void tmr_snapshot(unsigned long __far *ticks, unsigned long __far *bios);
; agi16's tick count and the BIOS's (0040:006Ch), both read in one
; interrupts-off section (FLAGS saved and restored), so that they belong
; to the same instant.
_tmr_snapshot proc far
        push    bp
        mov     bp,sp
        push    ds
        push    si
        push    di
        mov     ax,DGROUP
        mov     ds,ax
        assume  ds:DGROUP
        mov     ax,40h
        mov     es,ax
        pushf
        cli
        mov     bx,word ptr _tmr_count
        mov     cx,word ptr _tmr_count+2
        mov     si,es:[6Ch]
        mov     di,es:[6Eh]
        popf
        assume  ds:nothing
        les     dx,[bp+6]
        xchg    dx,bx
        mov     es:[bx],dx
        mov     es:[bx+2],cx
        les     bx,[bp+10]
        mov     es:[bx],si
        mov     es:[bx+2],di
        pop     di
        pop     si
        pop     ds
        pop     bp
        retf
_tmr_snapshot endp

; void __far *tmr_prev(void);      the handler tmr_install saved
; void __far *tmr_vector(void);    the INT 8 vector now
; void __far *tmr_handler(void);   agi16's handler
; For /timertest.
_tmr_prev proc far
        mov     ax,word ptr cs:old8
        mov     dx,word ptr cs:old8+2
        retf
_tmr_prev endp

_tmr_vector proc far
        push    ds
        xor     ax,ax
        mov     ds,ax
        pushf
        cli
        mov     ax,ds:[8*4]
        mov     dx,ds:[8*4+2]
        popf
        pop     ds
        retf
_tmr_vector endp

_tmr_handler proc far
        mov     ax,offset tmr_isr
        mov     dx,cs
        retf
_tmr_handler endp

TIMER_TEXT ends
        end

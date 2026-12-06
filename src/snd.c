/*
 * snd.c - PC speaker sound (snd.h)
 *
 * The first voice only, stepped by the timer interrupt (src/int8.asm,
 * snd_step), as docs/HARDWARE.md describes. The commands follow NAGI
 * (src/sound/sound_base.c and sound_gen.c at revision 12665a3e4e6a,
 * read as a behavioural reference, LICENSE-PROVENANCE.md), to be
 * confirmed against 2.936:
 *
 * - sound(n, f) stops the sound playing, which sets its flag, then
 *   resets f and plays n; f is set when the voice ends. A note of
 *   duration 0 is skipped, FFFF ends the voice.
 * - stop.sound, new.room and quit stop it the same way.
 * - f9 is set at start; with f9 clear, a sound ends at once, setting
 *   its flag (NAGI's tone callback gives nothing then, which ends the
 *   voice at its next tick; agi16 sets the flag at once, or at the start
 *   of the next cycle if f9 is cleared while it plays).
 *
 * The main loop and the handler share the playback record in int8.asm.
 * The main loop changes it only between snd_lock() and snd_unlock().
 * Each playback has an instance number; a completion is credited only to
 * the playback this module started last, and only by the main loop, so
 * that a logic never sees a flag change partway through a cycle, and a
 * completion left from a replaced sound never sets the new sound's flag.
 */

#include <stdio.h>
#include <stdlib.h>
#include <dos.h>
#include <libc16.h>

#include "agi16.h"
#include "snd.h"
#include "state.h"
#include "timer.h"

#define NONE 0xFFFFu

static unsigned instances;      /* the last instance number given */
static unsigned cur_inst;       /* the playback started; 0: none */
static unsigned cur_flag;       /* its flag */
static unsigned cur_num = NONE; /* its sound */
static const unsigned char __far *cur_voice;    /* its first note */

#define W16(p) ((p)[0] | ((unsigned)(p)[1] << 8))

static unsigned scan_num;

static void snd_fail(unsigned off, const char *what, unsigned n)
{
    err_begin();
    err_str("sound ");
    err_uint(scan_num);
    err_str(", offset ");
    err_hex(off, 4);
    err_str(": ");
    err_str(what);
    if (n != NONE)
        err_uint(n);
    err_end(EXIT_DATA);
}

void snd_scan(unsigned num, const unsigned char *res, unsigned len)
{
    unsigned v;

    scan_num = num;
    if (len < 8)
        snd_fail(0, "the voice offsets are cut off", NONE);
    for (v = 0; v < 4; v++) {
        unsigned p = W16(res + 2 * v);

        if (p < 8)
            snd_fail(2 * v, "voice offset into the header, voice ", v);
        /* notes of 5 bytes, up to an FF FF duration */
        for (;;) {
            if ((unsigned long)p + 2 > len)
                snd_fail(2 * v, "no FF FF at the end of voice ", v);
            if (W16(res + p) == 0xFFFFu)
                break;
            if ((unsigned long)p + 5 > len)
                snd_fail(p, "a note cut off in voice ", v);
            p += 5;
        }
    }
}

/* Detaches the playback and consumes a completion, both in one critical
   section, and turns the speaker off; returns the instance either
   belonged to that is the current one, or 0 */
static unsigned detach(void)
{
    unsigned f = snd_lock(), attached, done;

    attached = FP_SEG(snd_note) != 0 ? snd_inst : 0;
    snd_note = 0;
    done = snd_done;
    snd_done = 0;
    snd_speaker_off();
    snd_unlock(f);
    if (cur_inst != 0 && (attached == cur_inst || done == cur_inst))
        return cur_inst;
    return 0;
}

static void finished(void)
{
    flags[cur_flag] = 1;
    cur_inst = 0;
    cur_num = NONE;
    cur_voice = 0;
}

void snd_stop(void)
{
    if (detach() != 0)
        finished();
    cur_inst = 0;
    cur_num = NONE;
    cur_voice = 0;
}

void snd_forget(unsigned num)
{
    if (cur_inst != 0 && cur_num == num)
        snd_stop();
}

void snd_start(unsigned num, const unsigned char *res, unsigned f)
{
    unsigned fl;
    const unsigned char __far *voice;

    snd_stop();
    flags[f] = 0;
    if (!flags[F_SOUND]) {
        flags[f] = 1;                   /* sound off: ends at once */
        return;
    }
    if (++instances == 0)
        instances = 1;                  /* 0 means none */
    cur_inst = instances;
    cur_flag = f;
    cur_num = num;
    voice = (const unsigned char __far *)res + W16(res);
    cur_voice = voice;
    machine_changed |= MC_SPEAKER;
    /* published whole: the first tick steps from the note before the
       first (the voice offset is at least 8, so this stays in the
       block) to the first */
    fl = snd_lock();
    snd_note = voice - 5;
    snd_left = 1;
    snd_inst = cur_inst;
    snd_unlock(fl);
}

void snd_poll(void)
{
    unsigned f = snd_lock(), done = snd_done;

    snd_done = 0;
    snd_unlock(f);
    if (cur_inst == 0)
        return;                         /* a stale completion: dropped */
    if (done == cur_inst)
        finished();
    else if (!flags[F_SOUND])
        snd_stop();
}

void snd_restore(void)
{
    unsigned f;

    if (!(machine_changed & MC_SPEAKER))
        return;
    f = snd_lock();
    snd_note = 0;
    snd_done = 0;
    snd_speaker_off();
    snd_unlock(f);
    machine_changed &= ~MC_SPEAKER;
}

void snd_state(unsigned *num, unsigned *note, unsigned *speaker)
{
    unsigned f = snd_lock();
    const unsigned char __far *p = snd_note;

    *speaker = snd_speaker();
    snd_unlock(f);
    *num = NONE;
    *note = NONE;
    if (cur_inst != 0 && FP_SEG(p) != 0) {
        *num = cur_num;
        if (p >= cur_voice)
            *note = (unsigned)(p - cur_voice) / 5;
    }
}

/* ------------------------------------------------------------------ */
/* /sndtest */

static void put(const char *what, unsigned long n)
{
    char buf[12];

    fputs(what, stdout);
    fputs(libc16_ultoa(n, buf, 10), stdout);
    fputs("\n", stdout);
}

/* waits n ticks, or until the playback has ended on its own (n 0), or
   at most 2 seconds of BIOS time; returns the ticks waited */
static unsigned long wait(unsigned long n)
{
    unsigned long t = timer_ticks(), bios = timer_bios_ticks();

    for (;;) {
        unsigned f = snd_lock(), done = snd_done;

        snd_unlock(f);
        if (n == 0 ? done != 0 : timer_ticks() - t >= n)
            break;
        if (timer_bios_ticks() - bios > 36)
            break;
    }
    return timer_ticks() - t;
}

/* A sound resource of one voice (offsets all 8): notes of the given
   durations at divider 200, attenuation 0, then FF FF */
static unsigned char *voice(unsigned char *buf, const unsigned *dur,
                            unsigned n)
{
    unsigned i, p = 8;

    for (i = 0; i < 4; i++) {
        buf[2 * i] = 8;
        buf[2 * i + 1] = 0;
    }
    for (i = 0; i < n; i++, p += 5) {
        buf[p] = (unsigned char)dur[i];
        buf[p + 1] = (unsigned char)(dur[i] >> 8);
        buf[p + 2] = 200 >> 4;
        buf[p + 3] = 200 & 0x0F;
        buf[p + 4] = 0;
    }
    buf[p] = buf[p + 1] = 0xFF;
    snd_scan(0, buf, p + 2);
    return buf;
}

void snd_test(void)
{
    static const unsigned d_short[] = {2}, d_long[] = {600}, d_mid[] = {30};
    static unsigned d_zero[41];
    static unsigned char a[16], b[16], m[16], z[8 + 41 * 5 + 2];
    unsigned long t;
    unsigned i;

    for (i = 0; i < 40; i++)
        d_zero[i] = 0;
    d_zero[40] = 3;
    voice(a, d_short, 1);
    voice(b, d_long, 1);
    voice(m, d_mid, 1);
    voice(z, d_zero, 41);
    timer_install();

    flags[F_SOUND] = 0;
    snd_start(1, a, 10);
    put("f9 clear, flag at once: ", flags[10]);
    put("f9 clear, speaker: ", snd_speaker());
    flags[F_SOUND] = 1;

    /* replacement with a completion left pending */
    snd_start(1, a, 10);
    wait(0);
    put("A ended, flag before the main loop sees it: ", flags[10]);
    snd_start(2, b, 11);
    put("B started, A's flag: ", flags[10]);
    put("B started, B's flag: ", flags[11]);
    wait(10);
    snd_poll();
    put("B playing, B's flag: ", flags[11]);
    put("B playing, speaker: ", snd_speaker());

    /* stopping sets the flag once */
    snd_stop();
    put("B stopped, B's flag: ", flags[11]);
    put("B stopped, speaker: ", snd_speaker());
    flags[11] = 0;
    wait(10);
    snd_poll();
    snd_stop();
    put("stopped again, B's flag: ", flags[11]);

    /* a shared flag */
    snd_start(1, a, 12);
    wait(0);
    snd_start(3, m, 12);
    put("shared flag, B started: ", flags[12]);
    wait(10);
    snd_poll();
    put("shared flag, B playing: ", flags[12]);
    t = wait(0);
    snd_poll();
    put("shared flag, B ended: ", flags[12]);
    put("B's ticks, at least 20: ", t >= 20);
    put("ended, speaker: ", snd_speaker());

    /* 40 zero-length notes, then 3 ticks */
    snd_start(4, z, 13);
    t = wait(0);
    snd_poll();
    put("zero notes, flag: ", flags[13]);
    put("zero notes, 3 to 7 ticks: ", t >= 3 && t <= 7);

    /* forgetting another sound leaves this one; its own stops it */
    snd_start(3, m, 14);
    snd_forget(2);
    put("forget another, flag: ", flags[14]);
    snd_forget(3);
    put("forget its own, flag: ", flags[14]);
    put("forget its own, speaker: ", snd_speaker());
    machine_restore();
    exit(EXIT_OK);
}

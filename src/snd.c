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
 * agi16 touches the speaker only once it has played a sound
 * (MC_SPEAKER): stopping with nothing ever played, or with f9 clear,
 * leaves port 61h as it was. Once it has played, stopping and the exit
 * turn the speaker off, rather than restoring a tone found at start.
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
    if (machine_changed & MC_SPEAKER)
        snd_speaker_off();              /* only a speaker agi16 has used */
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

void snd_start(unsigned num, const unsigned char *res, unsigned len,
               unsigned f)
{
    unsigned fl;
    const unsigned char __far *voice;

    /* the handler moves only the offset (int8.asm, snd_step): the
       resource must not cross a segment, which res_alloc guarantees
       (heap.h); checked here so that a change there cannot go unseen */
    if ((unsigned long)FP_OFF(res) + len > 0x10000ul) {
        err_begin();
        err_str("sound ");
        err_uint(num);
        err_str(": its block crosses a segment");
        err_end(EXIT_NOMEM);
    }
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

/* The test's voices are timed from one baseline, taken just after a
   sound is published, and nothing is printed until the timing is over,
   so console output on a slow machine cannot shift what is measured. */

/* waits until n ticks after t0, or until the playback has ended on its
   own (n 0), or at most 2 seconds of BIOS time; returns the ticks since
   t0 */
static unsigned long wait_from(unsigned long t0, unsigned long n)
{
    unsigned long bios = timer_bios_ticks();

    for (;;) {
        unsigned f = snd_lock(), done = snd_done;

        snd_unlock(f);
        if (n == 0 ? done != 0 : timer_ticks() - t0 >= n)
            break;
        if (timer_bios_ticks() - bios > 36)
            break;
    }
    return timer_ticks() - t0;
}

static unsigned long wait(unsigned long n)
{
    return wait_from(timer_ticks(), n);
}

/* A sound resource of one voice (offsets all 8): notes of the given
   durations, at divider 200, attenuation 0, then FF FF; returns its
   length */
static unsigned voice(unsigned char *buf, const unsigned *dur, unsigned n)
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
    return p + 2;
}

#define ZEROS 40                        /* more than int8.asm's ZERO_MAX */

void snd_test(void)
{
    static const unsigned d_short[] = {2}, d_long[] = {600}, d_mid[] = {30};
    static unsigned d_zero[ZEROS + 1], d_gap[ZEROS + 2];
    static unsigned char a[16], b[16], m[16], z[8 + (ZEROS + 1) * 5 + 2],
        g[8 + (ZEROS + 2) * 5 + 2];
    unsigned la, lb, lm, lz, lg, sh_started, sh_playing, sh_ended,
        runs[8], nruns;
    unsigned long t0, t;
    unsigned i;
    char seq[16];

    for (i = 0; i < ZEROS; i++)
        d_zero[i] = d_gap[i + 1] = 0;
    d_zero[ZEROS] = 3;
    d_gap[0] = d_gap[ZEROS + 1] = 3;
    la = voice(a, d_short, 1);
    lb = voice(b, d_long, 1);
    lm = voice(m, d_mid, 1);
    lz = voice(z, d_zero, ZEROS + 1);
    lg = voice(g, d_gap, ZEROS + 2);

    /* agi16 leaves a speaker it has not used alone: on here (as another
       program might leave it), stopping, a sound with f9 clear, and
       forgetting all keep it on */
    snd_speaker_on();
    flags[F_SOUND] = 0;
    snd_stop();
    snd_start(1, a, la, 10);
    snd_forget(1);
    snd_poll();
    put("unused speaker kept on: ", snd_speaker());
    put("f9 clear, flag at once: ", flags[10]);
    snd_speaker_off();
    flags[F_SOUND] = 1;

    timer_install();

    /* replacement with a completion left pending */
    snd_start(1, a, la, 10);
    wait(0);
    put("A ended, flag before the main loop sees it: ", flags[10]);
    snd_start(2, b, lb, 11);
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

    /* a shared flag, and a 30-tick note's length from its publication:
       its first tick reads it, so it ends 30 or 31 ticks after t0 */
    snd_start(1, a, la, 12);
    wait(0);
    snd_start(3, m, lm, 12);
    t0 = timer_ticks();
    sh_started = flags[12];
    wait_from(t0, 10);
    snd_poll();
    sh_playing = flags[12];
    t = wait_from(t0, 0);
    snd_poll();
    sh_ended = flags[12];
    put("shared flag, B started: ", sh_started);
    put("shared flag, B playing: ", sh_playing);
    put("shared flag, B ended: ", sh_ended);
    put("B's 30 ticks, 30 or 31 from the start: ", t == 30 || t == 31);
    put("ended, speaker: ", snd_speaker());

    /* 40 zero-length notes, then 3 ticks: 3 ticks skipping (16 a tick),
       the 3rd also reading the note, which ends 3 ticks later */
    snd_start(4, z, lz, 13);
    t0 = timer_ticks();
    t = wait_from(t0, 0);
    snd_poll();
    put("zero notes, flag: ", flags[13]);
    put("zero notes, 5 or 6 ticks: ", t == 5 || t == 6);

    /* 3 ticks sounding, 40 zero-length notes, 3 ticks sounding: the
       speaker, sampled at each tick, is off while the zeros are skipped
       (2 ticks), not left on from the note before */
    t0 = timer_ticks();
    snd_start(5, g, lg, 14);
    for (i = 0; i < 12; ) {
        t = timer_ticks();
        if (t != t0) {
            seq[i++] = (char)('0' + snd_speaker());
            t0 = t;
        }
    }
    snd_poll();
    /* the runs of on and off after the first sounding tick (a tick
       before the publication may come first, silent) */
    nruns = 0;
    for (i = 0; i < 12 && seq[i] == '0'; i++)
        ;
    for (; i < 12 && nruns < 8; nruns++) {
        char c = seq[i];

        runs[nruns] = 0;
        while (i < 12 && seq[i] == c) {
            runs[nruns]++;
            i++;
        }
    }
    put("gap, ticks on: ", nruns > 0 ? runs[0] : 0);
    put("gap, ticks off: ", nruns > 1 ? runs[1] : 0);
    put("gap, ticks on again: ", nruns > 2 ? runs[2] : 0);
    put("gap, flag: ", flags[14]);

    /* forgetting another sound leaves this one; its own stops it */
    snd_start(3, m, lm, 15);
    snd_forget(2);
    put("forget another, flag: ", flags[15]);
    snd_forget(3);
    put("forget its own, flag: ", flags[15]);
    put("forget its own, speaker: ", snd_speaker());
    machine_restore();
    exit(EXIT_OK);
}

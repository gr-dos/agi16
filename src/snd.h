/*
 * snd.h - PC speaker sound (src/snd.c, src/int8.asm; docs/HARDWARE.md,
 * "Sound" and "Playback ownership and synchronisation")
 */

#ifndef AGI16_SND_H
#define AGI16_SND_H

/* Checks a sound resource res_load has loaded: the four voice offsets
   within it, and every voice a run of 5-byte notes ending with FF FF
   within it. A failure is a data error. */
void snd_scan(unsigned num, const unsigned char *res, unsigned len);

/* sound(n, f): stops the sound playing (setting its flag), resets f and
   plays the first voice of res, sound n, setting f when it ends. With
   f9 clear it plays nothing and sets f at once (NAGI). */
void snd_start(unsigned num, const unsigned char *res, unsigned len,
               unsigned f);

/* stop.sound, and new.room, quit and the exit: stops the sound playing,
   turns the speaker off, and sets the sound's flag once, if it belongs
   to the playback this module started. Safe with nothing playing. */
void snd_stop(void);

/* Before sound num's resource is freed: stops it if it is playing */
void snd_forget(unsigned num);

/* At the start of each cycle: a playback that ended on its own sets its
   flag; one playing while f9 has been cleared is stopped (NAGI ends it
   at its next tick). */
void snd_poll(void);

/* machine_restore(): detaches the playback and turns the speaker off,
   with no DOS or BIOS call, before the timer is restored. Clears
   MC_SPEAKER. */
void snd_restore(void);

/* For the dump's SND section: the sound playing (0xFFFF: none), the
   index of its note playing (0xFFFF before the first), and port 61h's
   speaker bits. */
void snd_state(unsigned *num, unsigned *note, unsigned *speaker);

/* /sndtest: replacement with a completion left pending, a shared flag,
   stopping and ending, with a voice of its own; reports each step and
   exits */
void snd_test(void);

/* src/int8.asm */
unsigned __cdecl snd_lock(void);
void __cdecl snd_unlock(unsigned flags);
unsigned __cdecl snd_speaker(void);
void __cdecl snd_speaker_off(void);
void __cdecl snd_speaker_on(void);      /* /sndtest only */
extern const unsigned char __far * volatile __cdecl snd_note;
extern volatile unsigned __cdecl snd_left;
extern volatile unsigned __cdecl snd_inst;
extern volatile unsigned __cdecl snd_done;

#endif

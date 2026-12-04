/*
 * state - record the machine state that agi16 must leave as it found it
 * (docs/ARCHITECTURE.md, "Machine-state harness")
 *
 *     state               print the state
 *     state /break:WHAT   change one part of it, so the tests can show
 *                         that the harness notices: video (mode 0Dh),
 *                         pit (60 Hz), speaker (on) or memory (a
 *                         16-paragraph block left allocated)
 *     state /restore      undo /break: mode 3, the BIOS PIT rate,
 *                         speaker off, the leaked block freed
 *     state /ticks:N      print the state, giving up the PIT
 *                         measurement after N passes (/ticks:0 always
 *                         fails), so the tests can show that a failed
 *                         measurement is rejected
 *
 * The exit status is 0, or 2 if the PIT measurement failed (the record
 * then says "pit reload: failed"), or 1 for a bad argument.
 *
 * tests/run.sh runs it before and after each agi16 run, and requires the
 * two records to be identical. It is built with agi16's toolchain but is
 * not part of agi16.exe.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dos.h>
#include <libc16.h>

#include "video.h"

unsigned __cdecl pit_read(void);
void __cdecl pit_set(unsigned reload);
unsigned __cdecl spk_get(void);
void __cdecl spk_set(unsigned bits);
void __cdecl vid_set_mode(unsigned mode);

/* The vectors agi16 hooks or that DOS gives it (HARDWARE.md). */
static const unsigned char vectors[] = { 0x08, 0x09, 0x1C, 0x23, 0x24 };

/* The BIOS tick count, which INT 8 advances about 18.2 times a second. */
#define BIOS_TICKS (*(volatile unsigned long __far *)MK_FP(0x40, 0x6C))

/* The tick count is read as two words, and a tick between them gives a
   torn value, so read it until two reads agree. */
static unsigned long ticks(void)
{
    unsigned long a, b;

    do {
        a = BIOS_TICKS;
        b = BIOS_TICKS;
    } while (a != b);
    return a;
}

/* Each wait gives up after this many passes, in case the ticks have
   stopped: far more than a fast emulator makes in two ticks. /ticks:N
   changes it. */
static unsigned long tick_wait_max = 100000000ul;

static void put_hex(unsigned n, int digits)
{
    char buf[5];
    int i;

    for (i = digits - 1; i >= 0; i--) {
        buf[i] = "0123456789ABCDEF"[n & 15];
        n >>= 4;
    }
    buf[digits] = '\0';
    fputs(buf, stdout);
}

static void put_uint(unsigned long n)
{
    char buf[12];

    fputs(libc16_ultoa(n, buf, 10), stdout);
}

/*
 * PIT channel 0's reload value. The counter can be read but the reload
 * cannot, so the counter is latched over two BIOS ticks (at least one
 * period at the BIOS rate) and the largest value is kept. In mode 3 the
 * count runs from the reload down by 2, so the largest is the reload, or
 * 65,534 for a reload of 0 (65,536). Samples are some hundreds of counts
 * apart on a slow machine, so the result is rounded up to a multiple of
 * 1,024: 65,536 at the BIOS rate, 20,480 for agi16's 60 Hz (19,886).
 * Returns 0 if a wait gave up.
 */
static unsigned long pit_reload(void)
{
    unsigned long n, start;
    unsigned max = 0;

    start = ticks();
    for (n = 0; ticks() == start; n++)
        if (n >= tick_wait_max)
            return 0;
    start = ticks();
    for (n = 0; ticks() - start < 2; n++) {
        unsigned c = pit_read();

        if (c > max)
            max = c;
        if (n >= tick_wait_max)
            return 0;
    }
    return ((unsigned long)max + 1023) / 1024 * 1024;
}

/* The largest free block of conventional memory, in paragraphs: INT 21h
   function 48h asked for 0FFFFh paragraphs fails and says. */
static unsigned free_paragraphs(void)
{
    union REGS r;

    r.h.ah = 0x48;
    r.x.bx = 0xFFFF;
    intdos(&r, &r);
    return r.x.bx;
}

/* The owner that /break:memory gives its block, so that DOS does not
   free it when state exits, and /restore can find it. No program has a
   PSP at segment 7. */
#define LEAK_OWNER 0x0007

/* Allocates 16 paragraphs and gives them to LEAK_OWNER. */
static void leak_memory(void)
{
    union REGS r;

    r.h.ah = 0x48;
    r.x.bx = 16;
    intdos(&r, &r);
    if (!r.x.cflag)
        *(unsigned __far *)MK_FP(r.x.ax - 1, 1) = LEAK_OWNER;
}

/* Frees every block LEAK_OWNER owns, walking the memory control blocks
   from the first (the word before the list of lists, INT 21h 52h). */
static void free_leaks(void)
{
    union REGS r;
    struct SREGS sr;
    unsigned seg;

    r.h.ah = 0x52;
    segread(&sr);
    intdosx(&r, &r, &sr);
    seg = *(unsigned __far *)MK_FP(sr.es, r.x.bx - 2);
    for (;;) {
        unsigned char type = *(unsigned char __far *)MK_FP(seg, 0);
        unsigned owner = *(unsigned __far *)MK_FP(seg, 1);
        unsigned size = *(unsigned __far *)MK_FP(seg, 3);

        if (type != 'M' && type != 'Z')
            break;              /* not a memory control block */
        if (owner == LEAK_OWNER) {
            r.h.ah = 0x49;
            sr.es = seg + 1;
            intdosx(&r, &r, &sr);
        }
        if (type == 'Z')
            break;
        seg += size + 1;
    }
}

/* Prints the record. Returns 0, or 2 if the PIT measurement failed. */
static int print_state(void)
{
    unsigned long reload;
    unsigned i;

    fputs("video mode: ", stdout);
    put_uint((unsigned)vid_get_mode());
    fputs("\n", stdout);
    for (i = 0; i < sizeof vectors; i++) {
        void (__interrupt __far *v)() = _dos_getvect(vectors[i]);

        fputs("int ", stdout);
        put_hex(vectors[i], 2);
        fputs(": ", stdout);
        put_hex(FP_SEG(v), 4);
        fputs(":", stdout);
        put_hex(FP_OFF(v), 4);
        fputs("\n", stdout);
    }
    reload = pit_reload();
    fputs("pit reload: ", stdout);
    if (reload != 0)
        put_uint(reload);
    else
        fputs("failed", stdout);
    fputs("\nspeaker: ", stdout);
    put_uint(spk_get());
    fputs("\nfree memory: ", stdout);
    put_uint(free_paragraphs());
    fputs(" paragraphs\n", stdout);
    return reload != 0 ? 0 : 2;
}

int main(int argc, char **argv)
{
    if (argc == 1)
        return print_state();
    if (argc == 2 && strnicmp(argv[1], "/ticks:", 7) == 0) {
        char *end;

        tick_wait_max = strtoul(argv[1] + 7, &end, 10);
        if (*end == '\0' && end != argv[1] + 7)
            return print_state();
    }
    if (argc == 2 && stricmp(argv[1], "/break:video") == 0) {
        vid_set_mode(0x0D);
        return 0;
    }
    if (argc == 2 && stricmp(argv[1], "/break:pit") == 0) {
        pit_set(19886);         /* 60 Hz, as agi16's timer will */
        return 0;
    }
    if (argc == 2 && stricmp(argv[1], "/break:speaker") == 0) {
        spk_set(3);
        return 0;
    }
    if (argc == 2 && stricmp(argv[1], "/break:memory") == 0) {
        leak_memory();
        return 0;
    }
    if (argc == 2 && stricmp(argv[1], "/restore") == 0) {
        vid_set_mode(3);
        pit_set(0);
        spk_set(0);
        free_leaks();
        return 0;
    }
    fputs("usage: state [/break:video|/break:pit|/break:speaker|/break:memory|/restore|/ticks:N]\n",
          stderr);
    return 1;
}

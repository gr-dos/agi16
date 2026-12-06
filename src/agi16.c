/*
 * agi16 - interpreter for Sierra AGI v2 games
 *
 * A native 16-bit real-mode DOS interpreter targeting the behaviour of
 * AGI 2.936 (docs/). Built with Open Watcom (large model), JWasm and
 * libc16.
 *
 * Milestone 1 is in progress (docs/MILESTONE-1.md): agi16 reads and
 * checks a game's files and resources, but does not run it yet.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <dos.h>
#include <libc16.h>

#include "agi16.h"
#include "dosio.h"
#include "heap.h"
#include "logic.h"
#include "number.h"
#include "snd.h"
#include "timer.h"
#include "gfx.h"
#include "pic.h"
#include "view.h"
#include "debug.h"
#include "res.h"
#include "video.h"

#ifndef VERSION
#define VERSION   "unknown"
#endif

static const char *progname = "agi16";

/* Writes "agi16: WHAT 'ARG'" and the --help hint to standard error. */
static void bad_arg(const char *what, const char *arg)
{
    fputs(progname, stderr);
    fputs(": ", stderr);
    fputs(what, stderr);
    fputs(" '", stderr);
    fputs(arg, stderr);
    fputs("'\n", stderr);
    fputs("Try 'agi16 --help' for more information.\n", stderr);
}

static void usage(FILE *fp)
{
    fputs(
        "Usage: agi16 [OPTION]... [DIR]\n"
        "Run the Sierra AGI v2 game in DIR (default: the current directory).\n"
        "\n"
        "      --info     show the memory, DOS version and display adapter, and exit\n"
        "  -h, --help     display this help and exit\n"
        "      --version  output version information and exit\n"
        "\n"
        "Test switches (docs/ARCHITECTURE.md):\n"
        "  /check         load and check every resource, list them, and exit\n"
        "  /nogfx         run the game without setting a video mode\n"
        "  /cycles:N      stop with status 0 after N interpreter cycles\n"
        "  /trace         print each logic command as it runs\n"
        "  /fast          run cycles back to back, ignoring the game's delay\n"
        "  /stats         at the end, print the cycles run and the ticks passed\n"
        "  /capture:FILE  at the end, write a framebuffer capture to FILE\n"
        "  /dump:FILE     at the end, write a logical dump to FILE\n"
        "  /keys:FILE     take keys, dumps and captures from the script FILE\n"
        "  /errout        write diagnostics to standard output\n"
        "  /int24test[:HH]  test the critical-error handler with the INT 24h\n"
        "                 flags HH (hex; default 38), and exit\n"
        "  /timertest     test installing and restoring the timer, and exit\n"
        "  /sndtest       test sound playback's flags and the speaker, and exit\n"
        "  /gfxtest:P     draw the test screens, capture them to P1.CAP-P3.CAP\n"
        "                 and the font to P.FNT, and exit\n"
        "  /fault:read:N  make the Nth file read meet a critical error\n"
        "  /fault:write:N make the Nth file write meet a critical error\n"
        "  /fault:full:N  make the Nth file write find the disk full\n"
        "  /fault:close:N make the Nth close of a written file fail\n"
        "  /fault:spans:N give the picture fill a stack of N spans\n"
        "  /fault:atexit  make registering the exit handler fail\n", fp);
}

static void put_uint(unsigned long n, FILE *fp)
{
    char buf[12];

    fputs(libc16_ultoa(n, buf, 10), fp);
}

/* Conventional memory in KB (INT 12h) and the DOS version (INT 21h
   function 30h), so that tests can see the machine they ran on. */
static void info(void)
{
    union REGS r;

    int86(0x12, &r, &r);
    fputs("memory: ", stdout);
    put_uint(r.x.ax, stdout);
    fputs(" KB\nDOS: ", stdout);
    r.h.ah = 0x30;
    intdos(&r, &r);
    put_uint(r.h.al, stdout);
    fputs(".", stdout);
    if (r.h.ah < 10)
        fputs("0", stdout);
    put_uint(r.h.ah, stdout);
    fputs("\nvideo mode: ", stdout);
    put_uint((unsigned)vid_get_mode(), stdout);
    fputs("\nEGA: ", stdout);
    fputs(vid_has_ega() ? "yes" : "no", stdout);
    fputs("\n", stdout);
}

/* Ctrl-Break, from INT 23h through libc16's SIGINT. DOS can be called
   here, so the exit is the usual one. */
static void __cdecl on_break(int sig)
{
    (void)sig;
    err_break();
}

/* /check: load every resource in turn, and list them with their sizes,
   then the OBJECT and WORDS.TOK counts and the heap's peak use. */
static void check_all(void)
{
    int kind;

    for (kind = 0; kind < RES_KINDS; kind++) {
        unsigned num;

        for (num = 0; num < res_count(kind); num++) {
            unsigned char *p;
            unsigned len;

            if (!res_exists(kind, num))
                continue;
            p = res_load(kind, num, &len);
            if (kind == RES_LOGIC)
                logic_scan(num, p, len);
            else if (kind == RES_PICTURE)
                pic_scan(num, p, len);
            else if (kind == RES_VIEW)
                view_scan(num, p, len);
            else if (kind == RES_SOUND)
                snd_scan(num, p, len);
            fputs(res_kind_name(kind), stdout);
            fputs(" ", stdout);
            put_uint(num, stdout);
            fputs(": ", stdout);
            put_uint(len, stdout);
            fputs(" bytes\n", stdout);
            res_free(p, len);
        }
    }
    fputs("objects: ", stdout);
    put_uint(obj_items, stdout);
    fputs(", animated: ", stdout);
    put_uint(obj_max_animated, stdout);
    fputs("\nwords: ", stdout);
    put_uint(words_count, stdout);
    fputs("\nheap peak: ", stdout);
    put_uint(heap_peak, stdout);
    fputs(" bytes\n", stdout);
}

/* /fault:KIND:N: N, from 1 to 65,535, after prefix characters of a.
   Reports a usage error and returns 0 if it is not. */
static int fault_count(const char *a, unsigned prefix, unsigned *n)
{
    unsigned long v;

    if (!num_parse(a + prefix, 65535u, &v) || v == 0) {
        bad_arg("bad fault count", a);
        return 0;
    }
    *n = (unsigned)v;
    return 1;
}

int main(int argc, char **argv)
{
    const char *dir = NULL;
    int check = 0, int24test = -1, timertest = 0, sndtest = 0, nogfx = 0;
    const char *gfxtest = NULL;
    unsigned long cycles = 0;
    int i;

    for (i = 1; i < argc; i++) {
        const char *a = argv[i];

        if (strcmp(a, "--help") == 0 || strcmp(a, "-h") == 0 ||
            strcmp(a, "-?") == 0) {
            usage(stdout);
            return EXIT_OK;
        } else if (strcmp(a, "--version") == 0) {
            fputs("agi16 (agi16) " VERSION "\n", stdout);
            return EXIT_OK;
        } else if (strcmp(a, "--info") == 0) {
            info();
            return EXIT_OK;
        } else if (stricmp(a, "/check") == 0) {
            check = 1;
        } else if (stricmp(a, "/nogfx") == 0) {
            nogfx = 1;
        } else if (stricmp(a, "/trace") == 0) {
            logic_trace = 1;
        } else if (stricmp(a, "/fast") == 0) {
            logic_fast = 1;
        } else if (stricmp(a, "/stats") == 0) {
            logic_stats = 1;
        } else if (strnicmp(a, "/cycles:", 8) == 0) {
            if (!num_parse(a + 8, 0xFFFFFFFFul, &cycles) || cycles == 0) {
                bad_arg("bad cycle count", a);
                return EXIT_USAGE;
            }
        } else if (stricmp(a, "/errout") == 0) {
            err_to_stdout();
        } else if (stricmp(a, "/int24test") == 0) {
            int24test = 0x38;           /* Fail, Retry and Ignore allowed */
        } else if (strnicmp(a, "/int24test:", 11) == 0) {
            char *end;
            unsigned long n = strtoul(a + 11, &end, 16);

            if (*end != '\0' || end == a + 11 || n > 0xFF) {
                bad_arg("bad INT 24h flags", a);
                return EXIT_USAGE;
            }
            int24test = (int)n;
        } else if (strnicmp(a, "/keys:", 6) == 0 && a[6] != '\0') {
            debug_keys_path = a + 6;
        } else if (strnicmp(a, "/dump:", 6) == 0 && a[6] != '\0') {
            debug_dump_path = a + 6;
        } else if (strnicmp(a, "/capture:", 9) == 0 && a[9] != '\0') {
            gfx_capture_path = a + 9;
        } else if (strnicmp(a, "/gfxtest:", 9) == 0 && a[9] != '\0' &&
                   strlen(a + 9) <= 6) {
            gfxtest = a + 9;
        } else if (stricmp(a, "/timertest") == 0) {
            timertest = 1;
        } else if (stricmp(a, "/sndtest") == 0) {
            sndtest = 1;
        } else if (stricmp(a, "/fault:atexit") == 0) {
            machine_fault_atexit = 1;
        } else if (strnicmp(a, "/fault:read:", 12) == 0) {
            if (!fault_count(a, 12, &dosio_fault_read))
                return EXIT_USAGE;
        } else if (strnicmp(a, "/fault:write:", 13) == 0) {
            if (!fault_count(a, 13, &dosio_fault_write))
                return EXIT_USAGE;
        } else if (strnicmp(a, "/fault:full:", 12) == 0) {
            if (!fault_count(a, 12, &dosio_fault_full))
                return EXIT_USAGE;
        } else if (strnicmp(a, "/fault:spans:", 13) == 0) {
            if (!fault_count(a, 13, &pic_span_limit))
                return EXIT_USAGE;
            if (pic_span_limit > PIC_SPANS) {
                bad_arg("bad fault count", a);
                return EXIT_USAGE;
            }
        } else if (strnicmp(a, "/fault:close:", 13) == 0) {
            if (!fault_count(a, 13, &dosio_fault_close))
                return EXIT_USAGE;
        } else if (a[0] == '-' || a[0] == '/') {
            bad_arg("unrecognized option", a);
            return EXIT_USAGE;
        } else if (dir != NULL) {
            bad_arg("extra operand", a);
            return EXIT_USAGE;
        } else {
            dir = a;
        }
    }

    dosio_init();
    if (int24test >= 0) {
        /* with the timer in, to see whether the handler restored it */
        timer_install();
        dosio_int24test((unsigned char)int24test);
    }
    if (timertest)
        timer_test();
    if (sndtest)
        snd_test();
    signal(SIGINT, on_break);

    /* /check and /nogfx set no video mode, so they need no EGA. */
    if (check) {
        res_init(dir);
        check_all();
        return EXIT_OK;
    }
    if (nogfx) {
        res_init(dir);
        logic_run(cycles, 0);
    }
    if (!vid_has_ega()) {
        fputs("agi16: an EGA or VGA adapter is required\n", stderr);
        return EXIT_USAGE;
    }
    if (gfxtest != NULL)
        gfx_test(gfxtest);
    res_init(dir);
    logic_run(cycles, 1);
    return EXIT_OK;                     /* not reached */
}

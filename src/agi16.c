/*
 * agi16 - interpreter for Sierra AGI v2 games
 *
 * A native 16-bit real-mode DOS interpreter targeting the behaviour of
 * AGI 2.936 (docs/). Built with Open Watcom (large model), JWasm and
 * libc16.
 *
 * This is the milestone 1 skeleton: it handles the command line and
 * checks for the EGA adapter that milestone 1 requires. The interpreter
 * itself is not written yet (docs/MILESTONE-1.md).
 */

#include <stdio.h>
#include <string.h>
#include <dos.h>
#include <libc16.h>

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
        "      --version  output version information and exit\n", fp);
}

static void put_uint(unsigned n, FILE *fp)
{
    char buf[8];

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

int main(int argc, char **argv)
{
    const char *dir = NULL;
    int i;

    for (i = 1; i < argc; i++) {
        const char *a = argv[i];

        if (strcmp(a, "--help") == 0 || strcmp(a, "-h") == 0 ||
            strcmp(a, "-?") == 0) {
            usage(stdout);
            return 0;
        } else if (strcmp(a, "--version") == 0) {
            fputs("agi16 (agi16) " VERSION "\n", stdout);
            return 0;
        } else if (strcmp(a, "--info") == 0) {
            info();
            return 0;
        } else if (a[0] == '-') {
            bad_arg("unrecognized option", a);
            return 1;
        } else if (dir != NULL) {
            bad_arg("extra operand", a);
            return 1;
        } else {
            dir = a;
        }
    }

    if (!vid_has_ega()) {
        fputs("agi16: an EGA or VGA adapter is required\n", stderr);
        return 1;
    }
    fputs("agi16: the interpreter is not implemented yet\n", stderr);
    return 1;
}

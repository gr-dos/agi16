/*
 * debug.c - the logical dump (debug.h)
 *
 * Format 1 (docs/ARCHITECTURE.md, "Logical dumps"), little-endian and
 * written field by field: "AGI16DMP", the format (16 bits), the cycle
 * (32 bits); then sections, each a 4-character tag and a 32-bit length,
 * then the data:
 *
 *   "VIS "  26,880 bytes: the visual plane, row by row, a colour a byte
 *   "PRI "  26,880 bytes: the priority plane
 *   "VARS"  256 bytes: v0-v255
 *   "FLAG"  32 bytes: f0-f255, f(n) in bit n mod 8 of byte n / 8
 *   "OBJS"  16 bytes for each animated object, from object 0 (obj.h,
 *           obj_record)
 *   "SND "  8 bytes: the sound playing (16 bits; FFFF none), the index of
 *           its note playing (16 bits; FFFF none, or before the first),
 *           port 61h's speaker bits (8 bits; 3 sounding), a zero byte,
 *           and the ticks since the cycle began (16 bits, at most
 *           FFFF), all sampled when the dump begins
 *
 * A reader skips sections it does not know, by their lengths. A dump file holds one record for each
 * dump: each key script dump line, then the end of the run.
 *
 * The key script (/keys:FILE): one action a line, "CYCLE ACTION", in
 * cycle order; blank lines and "#" comments are skipped:
 *
 *   N key A S        a key in cycle N: ASCII code A, scan code S
 *                    (decimal, or 0x hex; 0 0 is Ctrl-Break)
 *   N key NAME       up, down, left, right, home, end, pgup, pgdn,
 *                    stop (the keypad's 5), enter, esc, break
 *   N reply KEY      a key (A S or a NAME) for a text window waiting in
 *                    cycle N; the cycle's dump and capture lines before
 *                    it are done while the window is shown. A reply no
 *                    window took by the end of its cycle (or the quit
 *                    that ends it) is a usage error
 *   N dump           a record in the /dump file, at the end of cycle N
 *   N capture [F]    a capture to F (default: the /capture file), at
 *                    the end of cycle N; not with /nogfx
 *
 * Numbers are strict (number.h). Lines end with LF or CR LF; a NUL or a
 * stray CR is an error. With /keys the keyboard is read for Ctrl-Break
 * alone.
 */

#include <string.h>

#include "agi16.h"
#include "debug.h"
#include "heap.h"
#include "logic.h"
#include "number.h"
#include "dosio.h"
#include "gfx.h"
#include "obj.h"
#include "snd.h"
#include "state.h"
#include "timer.h"

const char *debug_dump_path;
const char *debug_keys_path;

static int dump_h = -1;

static void put16(unsigned char *b, unsigned v)
{
    b[0] = (unsigned char)v;
    b[1] = (unsigned char)(v >> 8);
}

static void put32(unsigned char *b, unsigned long v)
{
    put16(b, (unsigned)v);
    put16(b + 2, (unsigned)(v >> 16));
}

static void section(int h, const char *tag, unsigned long len,
                    const char *path)
{
    unsigned char b[8];

    memcpy(b, tag, 4);
    put32(b + 4, len);
    dosio_write(h, b, 8, path);
}

/* A plane of the packed buffer: the low nibbles, or the high ones. */
static void plane(int h, int high, const char *path)
{
    unsigned char row[GFX_W];
    unsigned x, y;

    for (y = 0; y < GFX_H; y++) {
        const unsigned char __far *p = gfx_buf + y * GFX_W;

        for (x = 0; x < GFX_W; x++)
            row[x] = (unsigned char)(high ? p[x] >> 4 : p[x] & 15);
        dosio_write(h, row, GFX_W, path);
    }
}

void debug_dump(const char *path, unsigned long cycle)
{
    unsigned char b[14], bits[FLAGS / 8], snd[8];
    unsigned i;
    int h;

    /* The sound plays on while the file is created and written, so it
       is sampled first, at the moment the rest of the record describes,
       with the ticks since the cycle began (saturating) to show it */
    {
        unsigned num, note, speaker;
        unsigned long age = timer_ticks() - logic_cycle_tick();

        snd_state(&num, &note, &speaker);
        put16(snd, num);
        put16(snd + 2, note);
        snd[4] = (unsigned char)speaker;
        snd[5] = 0;
        put16(snd + 6, age > 0xFFFFu ? 0xFFFFu : (unsigned)age);
    }
    if (dump_h < 0)
        dump_h = dosio_create(path);
    h = dump_h;

    memcpy(b, "AGI16DMP", 8);
    put16(b + 8, 1);
    put32(b + 10, cycle);
    dosio_write(h, b, 14, path);
    section(h, "VIS ", (unsigned long)GFX_W * GFX_H, path);
    plane(h, 0, path);
    section(h, "PRI ", (unsigned long)GFX_W * GFX_H, path);
    plane(h, 1, path);
    section(h, "VARS", VARS, path);
    dosio_write(h, vars, VARS, path);
    memset(bits, 0, sizeof bits);
    for (i = 0; i < FLAGS; i++)
        if (flags[i])
            bits[i / 8] |= (unsigned char)(1 << (i % 8));
    section(h, "FLAG", sizeof bits, path);
    dosio_write(h, bits, sizeof bits, path);
    section(h, "OBJS", (unsigned long)obj_count() * OBJ_RECORD, path);
    for (i = 0; i < obj_count(); i++) {
        unsigned char r[OBJ_RECORD];

        obj_record(i, r);
        dosio_write(h, r, OBJ_RECORD, path);
    }
    section(h, "SND ", sizeof snd, path);
    dosio_write(h, snd, sizeof snd, path);
}

void debug_dump_close(void)
{
    if (dump_h >= 0) {
        dosio_close(dump_h, debug_dump_path);
        dump_h = -1;
    }
}

/* ------------------------------------------------------------------ */
/* The key script */

#define KEYS_MAX_FILE 32768u    /* the largest script read */
#define KEYS_MAX_LINES 4096u    /* and the most lines */

#define K_KEY     0
#define K_DUMP    1
#define K_CAPTURE 2
#define K_REPLY   3
#define K_DONE    4             /* a key or reply taken, or a dump or
                                   capture done during a window */

struct action {
    unsigned long cycle;
    unsigned char kind;
    unsigned ax;
    const char *file;           /* capture: into the script's text */
};

static struct action *acts;
static unsigned nacts, next_act;
static unsigned long cur_cycle;

static const struct {
    const char *name;
    unsigned ax;
} key_names[] = {
    { "up", 0x4800 }, { "down", 0x5000 }, { "left", 0x4B00 },
    { "right", 0x4D00 }, { "home", 0x4700 }, { "end", 0x4F00 },
    { "pgup", 0x4900 }, { "pgdn", 0x5100 }, { "stop", 0x4C00 },
    { "enter", 0x1C0D }, { "esc", 0x011B }, { "break", 0x0000 },
};
#define KEY_NAMES (sizeof key_names / sizeof key_names[0])

static unsigned keys_line;

static void keys_fail(const char *what)
{
    err_begin();
    err_str(debug_keys_path);
    err_str(": line ");
    err_uint(keys_line);
    err_str(": ");
    err_str(what);
    err_end(EXIT_USAGE);
}

static void keys_file_fail(const char *what)
{
    err_begin();
    err_str(debug_keys_path);
    err_str(": ");
    err_str(what);
    err_end(EXIT_USAGE);
}

/* The next space-separated word at *p, ended in place; NULL if none */
static char *next_word(char **p)
{
    char *s = *p, *w;

    while (*s == ' ' || *s == '\t')
        s++;
    if (*s == '\0')
        return NULL;
    w = s;
    while (*s != '\0' && *s != ' ' && *s != '\t')
        s++;
    if (*s != '\0')
        *s++ = '\0';
    *p = s;
    return w;
}

static unsigned long number(const char *w, unsigned long max)
{
    unsigned long n;

    if (w == NULL)
        keys_fail("a number is missing");
    if (!num_parse(w, max, &n))
        keys_fail("not a number in range");
    return n;
}

void debug_keys_load(int video)
{
    int h = dosio_open(debug_keys_path);
    unsigned long size, last = 1;
    unsigned len, n, i;
    char *text, *line;

    if (h < 0)
        keys_file_fail("not found");
    size = dosio_size(h, debug_keys_path);
    if (size > KEYS_MAX_FILE)
        keys_file_fail("larger than 32768 bytes");
    len = (unsigned)size;
    text = res_alloc(len + 1, "key script", -1);
    if (dosio_read(h, text, len, debug_keys_path) != len)
        keys_file_fail("cut short while reading");
    dosio_close(h, debug_keys_path);
    text[len] = '\0';
    /* Lines end with LF or CR LF; the last may have neither. A NUL, or
       a CR anywhere else, would hide the rest of its line, so they are
       errors. At most one action a line. */
    for (n = 1, i = 0; i < len; i++) {
        keys_line = n;
        if (text[i] == '\0')
            keys_fail("a NUL byte");
        if (text[i] == '\r' && text[i + 1] != '\n')
            keys_fail("a CR not followed by LF");
        if (text[i] == '\n')
            n++;
    }
    if (n > KEYS_MAX_LINES)
        keys_file_fail("more than 4096 lines");
    acts = res_alloc(n * sizeof(struct action), "key script", -1);
    line = text;
    keys_line = 0;
    while (line != NULL) {
        char *nl = line, *p, *w, *kind;
        struct action *a;

        while (*nl != '\0' && *nl != '\n')
            nl++;
        if (*nl == '\n')
            *nl++ = '\0';
        else
            nl = NULL;
        keys_line++;
        for (p = line; *p != '\0'; p++)
            if (*p == '#' || *p == '\r') {
                *p = '\0';
                break;
            }
        p = line;
        line = nl;
        w = next_word(&p);
        if (w == NULL)
            continue;
        a = &acts[nacts++];
        a->cycle = number(w, 0xFFFFFFFFul);
        if (a->cycle == 0)
            keys_fail("cycles start at 1");
        if (a->cycle < last)
            keys_fail("the cycles are out of order");
        last = a->cycle;
        a->file = NULL;
        a->ax = 0;
        kind = next_word(&p);
        if (kind == NULL)
            keys_fail("an action is missing");
        if (stricmp(kind, "key") == 0 || stricmp(kind, "reply") == 0) {
            a->kind = (unsigned char)(stricmp(kind, "key") == 0 ? K_KEY
                                                               : K_REPLY);
            w = next_word(&p);
            if (w != NULL && ((w[0] | 0x20) >= 'a' && (w[0] | 0x20) <= 'z')) {
                unsigned k;

                for (k = 0; k < KEY_NAMES; k++)
                    if (stricmp(w, key_names[k].name) == 0)
                        break;
                if (k == KEY_NAMES)
                    keys_fail("unknown key name");
                a->ax = key_names[k].ax;
            } else {
                unsigned ascii = (unsigned)number(w, 255);

                a->ax = ascii | (unsigned)number(next_word(&p), 255) << 8;
            }
        } else if (stricmp(kind, "dump") == 0) {
            a->kind = K_DUMP;
            if (debug_dump_path == NULL)
                keys_fail("dump needs /dump:FILE");
        } else if (stricmp(kind, "capture") == 0) {
            a->kind = K_CAPTURE;
            a->file = next_word(&p);
            if (a->file == NULL && gfx_capture_path == NULL)
                keys_fail("capture needs a file or /capture:FILE");
            if (!video)
                keys_fail("capture needs video (not /nogfx)");
        } else {
            keys_fail("unknown action");
        }
        if (next_word(&p) != NULL)
            keys_fail("more than the action takes");
    }
}

void debug_cycle_begin(unsigned long n)
{
    cur_cycle = n;
}

/* A cycle's keys are all given before its dump and capture lines are
   done, whatever their order in the script. */
int debug_keys_next(unsigned *ax)
{
    unsigned i;

    for (i = next_act; i < nacts && acts[i].cycle == cur_cycle; i++)
        if (acts[i].kind == K_KEY) {
            *ax = acts[i].ax;
            acts[i].kind = K_DONE;
            return 1;
        }
    return 0;
}

static void dump_or_capture(const struct action *a)
{
    if (a->kind == K_REPLY) {
        /* a reply no window took: a print or prompt the script expected
           did not wait, which a test must not pass over */
        err_begin();
        err_str(debug_keys_path);
        err_str(": cycle ");
        err_uint(a->cycle);
        err_str(": a reply that no window took");
        err_end(EXIT_USAGE);
    }
    if (a->kind == K_DUMP)
        debug_dump(debug_dump_path, cur_cycle);
    else if (a->kind == K_CAPTURE)
        gfx_capture(a->file != NULL ? a->file : gfx_capture_path);
}

int debug_reply_next(unsigned *ax)
{
    unsigned i;

    for (i = next_act; i < nacts && acts[i].cycle == cur_cycle; i++) {
        struct action *a = &acts[i];

        if (a->kind == K_DUMP || a->kind == K_CAPTURE) {
            dump_or_capture(a);
            a->kind = K_DONE;
        } else if (a->kind == K_REPLY) {
            a->kind = K_DONE;
            *ax = a->ax;
            return 1;
        }
    }
    return 0;
}

void debug_no_reply(const char *what)
{
    err_begin();
    err_str(debug_keys_path);
    err_str(": cycle ");
    err_uint(cur_cycle);
    err_str(": ");
    err_str(what);
    err_str(", and the script has no reply for it");
    err_end(EXIT_USAGE);
}

void debug_cycle_end(void)
{
    while (next_act < nacts && acts[next_act].cycle <= cur_cycle) {
        dump_or_capture(&acts[next_act++]);
    }
}


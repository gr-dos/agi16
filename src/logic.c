/*
 * logic.c - the logic interpreter (logic.h)
 *
 * Bytecode (the AGI Specs, "Logic resources"): actions are a command
 * byte (00-AE) and one byte per argument; FF starts a condition, which
 * runs to the next FF and is followed by a 16-bit little-endian count of
 * bytes to skip when it is false; FE is a goto with a signed 16-bit
 * offset; inside a condition, FD negates the next test and a pair of FC
 * brackets tests joined by "or". Offsets in messages and the trace are
 * from the start of the bytecode.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <libc16.h>

#include "agi16.h"
#include "cmdtab.h"
#include "heap.h"
#include "logic.h"
#include "res.h"
#include "snd.h"
#include "state.h"
#include "timer.h"
#include "gfx.h"
#include "pic.h"
#include "debug.h"
#include "input.h"
#include "obj.h"
#include "text.h"
#include "view.h"

#define OP_IF    0xFF
#define OP_GOTO  0xFE
#define OP_NOT   0xFD
#define OP_OR    0xFC

/* Actions this module carries out */
#define A_RETURN      0
#define A_ASSIGNN     3
#define A_SET        12
#define A_RESET      13
#define A_NEW_ROOM   18
#define A_LOAD_SOUND 98
#define A_SOUND      99
#define A_STOP_SOUND 100
#define A_CALL       22
#define A_CALL_V     23
#define A_LOAD_PIC   24
#define A_DRAW_PIC   25
#define A_SHOW_PIC   26
#define A_DISCARD_PIC 27
#define A_SHOW_PRI_SCREEN 29
#define A_LOAD_VIEW  30
#define A_ANIMATE_OBJ 33
#define A_DRAW       35
#define A_POSITION   37
#define A_SET_VIEW   41
#define A_SET_KEY    121
#define A_PRINT     101
#define A_QUIT      134

/* Tests */
#define T_EQUALN      1
#define T_ISSET       7
#define T_CONTROLLER 12

unsigned char vars[VARS];
unsigned char flags[FLAGS];
char strings[STRINGS][STR_LEN];

int logic_trace;
int logic_fast;
int logic_stats;

static unsigned long ticks_start, bios_start;
static unsigned long cycle_tick;        /* when this cycle began */

unsigned long logic_cycle_tick(void)
{
    return cycle_tick;
}

/* Loaded resources. A logic's bytecode starts 2 bytes in. */
struct loaded {
    unsigned char *p;
    unsigned len;
};
static struct loaded logics[256], pictures[256], views[256], sounds[256];

static unsigned long cycle;

static unsigned word(const unsigned char *p)
{
    return p[0] | ((unsigned)p[1] << 8);
}

/* Starts "agi16: logic N, offset 0xOOOO: " for a data error. */
static void logic_error(unsigned num, unsigned off)
{
    err_begin();
    err_str("logic ");
    err_uint(num);
    err_str(", offset ");
    err_hex(off, 4);
    err_str(": ");
}

/* ------------------------------------------------------------------ */
/* Load-time scan */

static unsigned scan_num;
static const unsigned char *scan_code;
static unsigned scan_len;
static unsigned char *starts;           /* a bit per byte: a command starts */

static void scan_fail(unsigned off, const char *what, unsigned n)
{
    logic_error(scan_num, off);
    err_str(what);
    if (n != 0xFFFFu)
        err_uint(n);
    err_end(EXIT_DATA);
}

/* The offset after the arguments of a command at off with signature
   args, or a data error if they run past the bytecode. The end is
   worked out in 32 bits: a said near the end of a 64 KiB logic can
   claim up to 512 bytes, which would wrap in 16. */
static unsigned scan_args(unsigned off, const char *args)
{
    unsigned long end;

    if (args[0] == '*') {               /* said: a count, then words */
        if ((unsigned long)off + 2 > scan_len)
            scan_fail(off, "the arguments run past the end of the bytecode",
                      0xFFFFu);
        end = (unsigned long)off + 2 + 2ul * scan_code[off + 1];
    } else {
        end = (unsigned long)off + 1 + strlen(args);
    }
    if (end > scan_len)
        scan_fail(off, "the arguments run past the end of the bytecode",
                  0xFFFFu);
    return (unsigned)end;
}

/* A jump at off to dest (which may be negative, or past the end). On the
   second pass, it must be the start of a command, or the end. */
static void scan_dest(unsigned off, long dest, int pass)
{
    if (dest < 0 || dest > (long)scan_len)
        scan_fail(off, "jumps outside the bytecode", 0xFFFFu);
    if (pass == 2 && dest != (long)scan_len &&
        !(starts[(unsigned)dest >> 3] & (1 << ((unsigned)dest & 7))))
        scan_fail(off, "jumps into the middle of a command at offset ",
                  (unsigned)dest);
}

/* The offset after the condition starting at off (at its FF). */
static unsigned scan_cond(unsigned off)
{
    unsigned pc = off + 1;
    int in_or = 0, negate = 0;

    for (;;) {
        unsigned char b;

        if (pc >= scan_len)
            scan_fail(off, "the condition runs past the end", 0xFFFFu);
        b = scan_code[pc];
        if (b == OP_IF) {
            if (in_or)
                scan_fail(pc, "an or is not closed", 0xFFFFu);
            if (negate)
                scan_fail(pc, "not is not followed by a test", 0xFFFFu);
            return pc + 1;
        }
        if (b == OP_NOT) {
            if (negate)
                scan_fail(pc, "not is not followed by a test", 0xFFFFu);
            negate = 1;
            pc++;
        } else if (b == OP_OR) {
            if (negate)
                scan_fail(pc, "not is not followed by a test", 0xFFFFu);
            in_or = !in_or;
            pc++;
        } else {
            if (b == 0 || b >= CMD_TESTS)
                scan_fail(pc, "unknown test command ", b);
            pc = scan_args(pc, cmd_tests[b].args);
            negate = 0;
        }
    }
}

static void scan_pass(int pass)
{
    unsigned pc = 0;

    while (pc < scan_len) {
        unsigned char op = scan_code[pc];

        if (pass == 1)
            starts[pc >> 3] |= (unsigned char)(1 << (pc & 7));
        if (op == OP_IF) {
            unsigned end = scan_cond(pc);

            if (end + 2 > scan_len)
                scan_fail(pc, "the condition's skip count is past the end",
                          0xFFFFu);
            scan_dest(pc, (long)end + 2 + word(scan_code + end), pass);
            pc = end + 2;
        } else if (op == OP_GOTO) {
            if (pc + 3 > scan_len)
                scan_fail(pc, "the goto's offset is past the end", 0xFFFFu);
            scan_dest(pc, (long)pc + 3 + (int)word(scan_code + pc + 1), pass);
            pc += 3;
        } else if (op < CMD_ACTIONS) {
            pc = scan_args(pc, cmd_actions[op].args);
        } else {
            scan_fail(pc, "unknown action command ", op);
        }
    }
}

void logic_scan(unsigned num, const unsigned char *res, unsigned len)
{
    unsigned bits;

    scan_num = num;
    scan_code = res + 2;
    scan_len = word(res);               /* res_load checked it */
    (void)len;
    bits = scan_len / 8 + 1;
    starts = res_alloc(bits, "logic scan", (int)num);
    memset(starts, 0, bits);
    scan_pass(1);
    scan_pass(2);
    res_free(starts, bits);
}

/* ------------------------------------------------------------------ */
/* Resources the logics load */

static void load(struct loaded *t, int kind, unsigned num)
{
    if (t[num].p == NULL) {
        t[num].p = res_load(kind, num, &t[num].len);
        if (kind == RES_LOGIC)
            logic_scan(num, t[num].p, t[num].len);
        else if (kind == RES_PICTURE)
            pic_scan(num, t[num].p, t[num].len);
        else if (kind == RES_VIEW)
            view_scan(num, t[num].p, t[num].len);
        else if (kind == RES_SOUND)
            snd_scan(num, t[num].p, t[num].len);
    }
}

static void discard(struct loaded *t, unsigned num)
{
    if (t == sounds && t[num].p != NULL)
        snd_forget(num);                /* detached before it is freed */
    res_free(t[num].p, t[num].len);
    t[num].p = NULL;
}

/* ------------------------------------------------------------------ */
/* The trace (/trace) */

static void out_str(const char *s)
{
    fputs(s, stdout);
}

static void out_uint(unsigned long n)
{
    char buf[12];

    fputs(libc16_ultoa(n, buf, 10), stdout);
}

static void out_hex4(unsigned n)
{
    char buf[5];
    int i;

    for (i = 3; i >= 0; i--) {
        buf[i] = "0123456789ABCDEF"[n & 15];
        n >>= 4;
    }
    buf[4] = '\0';
    fputs(buf, stdout);
}

/* "CYCLE LOGIC:OFFSET " */
static void trace_where(unsigned num, unsigned off)
{
    out_uint(cycle);
    out_str(" ");
    out_uint(num);
    out_str(":");
    out_hex4(off);
    out_str(" ");
}

/* "name(a,b,...)", with each argument shown with its letter (v10, f5,
   m1, o0 ...), except numbers. */
static void trace_cmd(const struct cmd *c, const unsigned char *a)
{
    const char *s;

    out_str(c->name);
    out_str("(");
    if (c->args[0] == '*') {
        unsigned i, n = a[0];

        for (i = 0; i < n; i++) {
            if (i > 0)
                out_str(",");
            out_uint(word(a + 1 + 2 * i));
        }
    } else {
        for (s = c->args; *s != '\0'; s++, a++) {
            char letter[2];

            if (s != c->args)
                out_str(",");
            if (*s != 'n') {
                letter[0] = *s;
                letter[1] = '\0';
                out_str(letter);
            }
            out_uint(*a);
        }
    }
    out_str(")");
}

/* ------------------------------------------------------------------ */
/* Running */

const char *logic_message(unsigned lnum, unsigned num)
{
    const unsigned char *p = logics[lnum].p;
    unsigned base, count, moff = 0;

    if (p == NULL)
        return NULL;
    base = 2 + word(p) + 1;
    count = p[base - 1];
    if (num >= 1 && num <= count)
        moff = word(p + base + 2 + 2 * (num - 1));
    return moff != 0 ? (const char *)p + base + moff : NULL;
}

/* The message num of logic lnum, checked to exist. */
static const char *message(unsigned lnum, unsigned off, unsigned num)
{
    const unsigned char *p = logics[lnum].p;
    unsigned base = 2 + word(p) + 1, count = p[base - 1], moff = 0;

    if (num >= 1 && num <= count)
        moff = word(p + base + 2 + 2 * (num - 1));
    if (moff == 0) {
        logic_error(lnum, off);
        err_str("message ");
        err_uint(num);
        err_str(" does not exist");
        err_end(EXIT_DATA);
    }
    return (const char *)p + base + moff;
}

/* After a traced command: the text of each message argument, in
   quotes, with control characters as \xHH. */
static void trace_messages(unsigned lnum, unsigned off, const struct cmd *c,
                           const unsigned char *a)
{
    const char *s;

    for (s = c->args; *s != '\0' && *s != '*'; s++, a++) {
        const unsigned char *m;

        if (*s != 'm')
            continue;
        out_str(" \"");
        for (m = (const unsigned char *)message(lnum, off, *a); *m; m++) {
            char ch[5];

            if (*m < 0x20 || *m == '"' || *m == '\\' || *m >= 0x7F) {
                ch[0] = '\\';
                ch[1] = 'x';
                ch[2] = "0123456789ABCDEF"[*m >> 4];
                ch[3] = "0123456789ABCDEF"[*m & 15];
                ch[4] = '\0';
            } else {
                ch[0] = (char)*m;
                ch[1] = '\0';
            }
            out_str(ch);
        }
        out_str("\"");
    }
}

/* Checks a command's arguments against their kinds (COVERAGE.md). */
static void check_args(unsigned lnum, unsigned off, const struct cmd *c,
                       const unsigned char *a)
{
    const char *s;

    if (c->args[0] == '*')
        return;
    for (s = c->args; *s != '\0'; s++, a++) {
        unsigned limit;
        const char *what;

        switch (*s) {
        case 'm':
            message(lnum, off, *a);
            continue;
        case 'o': limit = obj_max_animated; what = "object "; break;
        case 'i': limit = obj_items; what = "inventory item "; break;
        case 's': limit = STRINGS; what = "string "; break;
        case 'c': limit = CONTROLLERS; what = "controller "; break;
        case 'n':
        case 'v':
        case 'f':
        case 'w':
            continue;               /* any byte is one */
        default:
            /* scripts/agitables.py allows no other letter */
            logic_error(lnum, off);
            err_str(c->name);
            err_str(": unknown argument type in the command table");
            err_end(EXIT_DATA);
        }
        if (*a >= limit) {
            logic_error(lnum, off);
            err_str(c->name);
            err_str(": ");
            err_str(what);
            err_uint(*a);
            err_str(" does not exist");
            err_end(EXIT_DATA);
        }
    }
}

static void not_implemented(unsigned lnum, unsigned off, const char *what,
                            const char *name)
{
    logic_error(lnum, off);
    err_str(what);
    err_str(name);
    err_str(" is not implemented yet");
    err_end(EXIT_DATA);
}

static int test(unsigned lnum, unsigned off, unsigned char t,
                const unsigned char *a)
{
    check_args(lnum, off, &cmd_tests[t], a);
    switch (t) {
    case T_EQUALN:
        return vars[a[0]] == a[1];
    case T_ISSET:
        return flags[a[0]] != 0;
    case T_CONTROLLER:
        return input_controller(a[0]);
    }
    not_implemented(lnum, off, "test command ", cmd_tests[t].name);
    return 0;
}

/*
 * Evaluates the condition at code[*pc] (its FF), leaving *pc after the
 * closing FF; traces it as "if (...)" when tracing.
 *
 * Tests are evaluated left to right and only as far as needed (the AGI
 * Specs, "Logic resources", the if handler): once a test outside an or
 * is false the whole condition is false, and once a test inside an or is
 * true the or is true. The tests after that are skipped over, not run;
 * the trace shows them in square brackets. (To be confirmed against
 * 2.936 by a fixture whose skipped test would have a visible effect.)
 */
static int condition(unsigned lnum, const unsigned char *code, unsigned *pc)
{
    unsigned p = *pc + 1;
    int result = 1, in_or = 0, or_result = 0, negate = 0;
    int sep = 0;                /* a term has been traced before */

    if (logic_trace)
        out_str("if (");
    for (;;) {
        unsigned char b = code[p];

        if (b == OP_IF) {
            p++;
            break;
        }
        if (b == OP_NOT) {
            negate = 1;
            p++;
        } else if (b == OP_OR && !in_or) {
            if (logic_trace) {
                if (sep)
                    out_str(" && ");
                out_str("(");
            }
            in_or = 1;
            or_result = 0;
            sep = 0;
            p++;
        } else if (b == OP_OR) {
            if (logic_trace)
                out_str(")");
            in_or = 0;
            result &= or_result;
            sep = 1;
            p++;
        } else {
            const struct cmd *c = &cmd_tests[b];
            unsigned n = c->args[0] == '*' ? 1 + 2u * code[p + 1]
                                          : (unsigned)strlen(c->args);
            /* Needed unless the condition is already false, or this or
               already true. */
            int run = result && !(in_or && or_result);

            if (logic_trace) {
                if (sep)
                    out_str(in_or ? " || " : " && ");
                if (!run)
                    out_str("[");
                if (negate)
                    out_str("!");
                trace_cmd(c, code + p + 1);
                if (!run)
                    out_str("]");
            }
            if (run) {
                int v = test(lnum, p, b, code + p + 1);

                if (negate)
                    v = !v;
                if (in_or)
                    or_result |= v;
                else
                    result &= v;
            }
            negate = 0;
            sep = 1;
            p += 1 + n;
        }
    }
    if (logic_trace) {
        out_str(") -> ");
        out_str(result ? "true\n" : "false\n");
    }
    *pc = p;
    return result;
}

/* new.room (the AGI Specs): the room's resources are discarded, except
   logic 0; v1 becomes the old room and v0 the new; f5 is set for the
   next cycle; the objects are reset (obj_new_room); the sound is stopped,
   setting its flag, before its resource is freed (NAGI); the controllers
   are cleared; the new room's logic is loaded. */
static void new_room(unsigned room)
{
    unsigned i;

    snd_stop();
    for (i = 0; i < 256; i++)
        discard(sounds, i);
    for (i = 1; i < 256; i++)
        discard(logics, i);
    for (i = 0; i < 256; i++) {
        discard(pictures, i);
        discard(views, i);
    }
    vars[V_PREV_ROOM] = vars[V_ROOM];
    vars[V_ROOM] = (unsigned char)room;
    flags[F_NEW_ROOM] = 1;
    obj_new_room();
    input_new_room();
    load(logics, RES_LOGIC, room);
}

static int with_video;

/* The end of a run, after quit or the last cycle: with video, the last
   frame blitted; the key script's dump and capture lines for this cycle
   if quit ended it early (as the cycle stands: no further step); the
   capture (/capture) and the final dump record; then the machine
   restored, /stats, and status 0. */
static void finish(void)
{
    unsigned long ticks, bios;

    /* The interval /stats reports: from after the start-up (the timer
       and the mode set) to here, on both clocks, each end one snapshot */
    timer_snapshot(&ticks, &bios);
    ticks -= ticks_start;
    bios -= bios_start;

    if (with_video)
        gfx_flush();
    debug_cycle_end();          /* nothing left after a complete cycle */
    if (with_video && gfx_capture_path != NULL)
        gfx_capture(gfx_capture_path);
    if (debug_dump_path != NULL) {
        debug_dump(debug_dump_path, cycle);
        debug_dump_close();
    }
    machine_restore();
    if (logic_stats) {
        out_str("cycles: ");
        out_uint(cycle);
        out_str("\nticks: ");
        out_uint(ticks);
        out_str("\nbios ticks: ");
        out_uint(bios);
        out_str("\nfill spans: ");
        out_uint(pic_spans_peak);
        out_str("\nheap in use: ");
        out_uint(heap_used);
        out_str("\n");
    }
    exit(EXIT_OK);
}

/* Runs logic num from the start. Returns 1 if new.room ended the cycle
   (the caller must stop at once: the logic it was running may be gone),
   else 0. */
static int run(unsigned num, unsigned depth)
{
    const unsigned char *code = logics[num].p + 2;
    unsigned len = word(logics[num].p), pc = 0;

    while (pc < len) {
        unsigned char op = code[pc];
        unsigned off = pc;
        const unsigned char *a;
        const struct cmd *c;

        if (op == OP_IF) {
            int r;

            if (logic_trace)
                trace_where(num, off);
            r = condition(num, code, &pc);
            if (r)
                pc += 2;
            else
                pc += 2 + word(code + pc);
            continue;
        }
        if (op == OP_GOTO) {
            pc += 3 + (int)word(code + pc + 1);
            if (logic_trace) {
                trace_where(num, off);
                out_str("goto ");
                out_hex4(pc);
                out_str("\n");
            }
            continue;
        }
        c = &cmd_actions[op];
        a = code + pc + 1;
        pc += 1 + (unsigned)strlen(c->args);
        check_args(num, off, c, a);
        if (logic_trace) {
            trace_where(num, off);
            trace_cmd(c, a);
            trace_messages(num, off, c, a);
            out_str("\n");
        }
        switch (op) {
        case A_RETURN:
            return 0;
        case A_ASSIGNN:
            vars[a[0]] = a[1];
            break;
        case A_SET:
            flags[a[0]] = 1;
            break;
        case A_RESET:
            flags[a[0]] = 0;
            break;
        case A_NEW_ROOM:
            new_room(a[0]);
            return 1;
        case A_CALL:
        case A_CALL_V: {
            unsigned callee = op == A_CALL ? a[0] : vars[a[0]];
            int temporary = logics[callee].p == NULL;

            if (depth + 1 > CALL_DEPTH_MAX) {
                logic_error(num, off);
                err_str("more than ");
                err_uint(CALL_DEPTH_MAX);
                err_str(" logics deep in calls");
                err_end(EXIT_DATA);
            }
            /* A logic that was not loaded is loaded for the call only. */
            load(logics, RES_LOGIC, callee);
            if (run(callee, depth + 1))
                return 1;
            if (temporary)
                discard(logics, callee);
            break;
        }
        case A_LOAD_PIC:
            load(pictures, RES_PICTURE, vars[a[0]]);
            break;
        case A_DRAW_PIC: {
            unsigned n = vars[a[0]];

            /* The objects are erased first and drawn again after
               (ARCHITECTURE.md, "Picture changes"); until show.pic,
               nothing reaches the screen, not even changes marked
               earlier in this cycle. */
            if (pictures[n].p == NULL) {
                logic_error(num, off);
                err_str("draw.pic: picture ");
                err_uint(n);
                err_str(" is not loaded");
                err_end(EXIT_DATA);
            }
            text_draw_pic();            /* before the buffer changes */
            obj_pic_shown = 0;
            gfx_dirty_clear();
            obj_erase_all();
            pic_draw(n, pictures[n].p);
            obj_draw_all();
            break;
        }
        case A_SHOW_PIC:
            text_show_pic();
            obj_pic_shown = 1;
            gfx_dirty_all();
            gfx_flush();
            break;
        case A_DISCARD_PIC:
            discard(pictures, vars[a[0]]);
            break;
        case A_SHOW_PRI_SCREEN:
            /* The priority screen until a key is pressed (the AGI
               Specs), then the picture again; with no display, nothing.
               Its keys reach neither v19 nor the controllers (to be
               confirmed against 2.936). The priority shown is the
               buffer's, that of the last picture drawn. If that picture
               has not been shown, the screen it replaces is kept and
               put back, so that the picture stays unseen until show.pic
               (ARCHITECTURE.md, "Picture changes"; agi16's policy until
               2.936's is observed). */
            if (with_video) {
                int unshown = !obj_pic_shown;

                if (unshown)
                    gfx_keep();
                gfx_show_priority(1);
                input_wait_key();
                if (unshown)
                    gfx_put_kept();
                else
                    gfx_show_priority(0);
            }
            break;
        case A_LOAD_VIEW:
            load(views, RES_VIEW, a[0]);
            break;
        case A_ANIMATE_OBJ:
            obj_animate(a[0]);
            break;
        case A_SET_VIEW:
            if (views[a[1]].p == NULL) {
                logic_error(num, off);
                err_str("set.view: view ");
                err_uint(a[1]);
                err_str(" is not loaded");
                err_end(EXIT_DATA);
            }
            obj_set_view(a[0], a[1], views[a[1]].p);
            break;
        case A_POSITION:
            obj_position(a[0], a[1], a[2]);
            break;
        case A_DRAW:
            if (!obj_draw(a[0])) {
                logic_error(num, off);
                err_str("draw: object ");
                err_uint(a[0]);
                err_str(" has no view");
                err_end(EXIT_DATA);
            }
            break;
        case A_SET_KEY:
            input_set_key(a[0], a[1], a[2]);
            break;
        case A_PRINT:
            text_print(message(num, off, a[0]), num);
            break;
        case A_LOAD_SOUND:
            load(sounds, RES_SOUND, a[0]);
            break;
        case A_SOUND:
            if (sounds[a[0]].p == NULL) {
                logic_error(num, off);
                err_str("sound: sound ");
                err_uint(a[0]);
                err_str(" is not loaded");
                err_end(EXIT_DATA);
            }
            snd_start(a[0], sounds[a[0]].p, sounds[a[0]].len, a[1]);
            break;
        case A_STOP_SOUND:
            snd_stop();
            break;
        case A_QUIT:
            /* the sound stops first, setting its flag, even if play goes
               on; quit(1) at once; quit(0) asks first (NAGI) */
            snd_stop();
            if (a[0] == 1 || text_quit_prompt())
                finish();
            break;
        default:
            not_implemented(num, off, "action command ", c->name);
            break;
        }
    }
    return 0;                           /* ran off the end: a return */
}

void logic_run(unsigned long max_cycles, int video)
{
    unsigned long last;

    /* The start of the game is a new.room to room 0, so f5 is set for
       the first cycle (to be confirmed against 2.936). */
    if (debug_keys_path != NULL)
        debug_keys_load(video);
    load(logics, RES_LOGIC, 0);
    flags[F_NEW_ROOM] = 1;
    flags[F_SOUND] = 1;                 /* sound on (NAGI) */
    gfx_alloc();
    obj_init();
    timer_install();
    with_video = video;
    if (video)
        gfx_install();
    timer_snapshot(&ticks_start, &bios_start);
    last = cycle_tick = ticks_start;
    /* The cycle count never wraps: with no limit it stops at
       4,294,967,295, and /cycles can be as high as that. */
    for (cycle = 1;; cycle += cycle != 0xFFFFFFFFul) {
        /* The main loop, steps 1-3 (ARCHITECTURE.md): the controllers
           and v19 cleared; wait until v10 twentieths of a second have
           passed since the last cycle began, polling the keyboard, as
           NAGI does, so that keys are taken as soon as they come; a
           sound that ended sets its flag; then the keyboard is polled
           once more. */
        input_cycle_start();
        debug_cycle_begin(cycle);
        if (!logic_fast)
            while (timer_ticks() - last <
                   (unsigned long)vars[V_DELAY] * TICKS_PER_DELAY)
                input_poll();
        snd_poll();
        input_poll();
        last = cycle_tick = timer_ticks();
        /* Steps 4-7: ego's direction, logic 0, the objects, the
           screen */
        obj_cycle_before();
        if (!run(0, 0))
            flags[F_NEW_ROOM] = 0;      /* a cycle without new.room */
        vars[V_OBJ] = 0;
        vars[V_OBJ_EDGE] = 0;
        obj_cycle_after();
        gfx_flush();
        debug_cycle_end();              /* the key script's dumps */
        if (cycle == max_cycles)
            break;
    }
    finish();
}

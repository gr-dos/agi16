/*
 * obj.c - animated objects (obj.h)
 *
 * The rules here are the AGI Specs' where they say, and otherwise NAGI's
 * (src/view/ at revision 12665a3e4e6a, read as a behavioural reference,
 * LICENSE-PROVENANCE.md); "(NAGI)" marks each, to be confirmed against
 * 2.936. Only what the milestone 1 commands can reach is here: normal
 * motion and cycling, with ego's direction from v6; fixed priorities,
 * blocks, other motions and the ignore flags come with their commands.
 *
 * Drawing (ARCHITECTURE.md, "Compositing and buffer ownership"): drawn
 * objects are in one of two lists, updating or stationary, each drawn in
 * order of y (then object number) and erased in reverse. Each entry
 * keeps the bytes of the packed buffer under the cel, which erasing puts
 * back; its save area is kept and reused within a room, and grows when a
 * cel needs more. After new.room each list's save areas are freed at its
 * next erase, which is the last use of the old room's saved bytes.
 */

#include <string.h>

#include "agi16.h"
#include "gfx.h"
#include "heap.h"
#include "obj.h"
#include "res.h"
#include "state.h"
#include "view.h"

/* Object flags (as NAGI's, for the ones the milestone needs) */
#define O_DRAWN   0x01
#define O_UPDATE  0x02
#define O_CYCLE   0x04
#define O_ANIMATE 0x08
#define O_REPOS   0x10          /* moved by set.cel: no step this time */

#define HORIZON_START 36

struct obj {
    int x, y;                   /* left edge, bottom row */
    int px, py;                 /* where the last step started (NAGI) */
    const unsigned char *view, *loopp, *cel;
    unsigned char viewnum, loop, loops, celnum, cels, w, h;
    unsigned char step_size, step_time, step_count;
    unsigned char cycle_time, cycle_count;
    unsigned char dir, pri, flags;
};

struct entry {
    unsigned char o, w, h;
    int x, top;
    unsigned char __far *save;
    unsigned cap;
};

#define UPDATING   0
#define STATIONARY 1

static struct obj *objs;
static unsigned nobjs;
static struct entry *lists[2];
static unsigned nlist[2];
/* Set by new.room: the list's save areas, sized for the old room, are
   freed after its next erase, once nothing in them is needed */
static unsigned char shrink[2];
static unsigned char horizon = HORIZON_START;

int obj_pic_shown;

/* The direction's step in x and y, 0 (still) and 1 (up) to 8 (up and
   left) clockwise (the AGI Specs) */
static const signed char dx[9] = { 0, 0, 1, 1, 1, 0, -1, -1, -1 };
static const signed char dy[9] = { 0, -1, -1, 0, 1, 1, 1, 0, -1 };

/* The loop for each direction, with 2-3 loops and with 4; others keep
   their loop (NAGI: 2.936 changes no loop for a view with more than 4) */
#define KEEP 4
static const unsigned char loop_small[9] = { KEEP, KEEP, 0, 0, 0, KEEP,
                                             1, 1, 1 };
static const unsigned char loop_large[9] = { KEEP, 3, 0, 0, 0, 2, 1, 1, 1 };

static void obj_fail(unsigned o, const char *what)
{
    err_begin();
    err_str("object ");
    err_uint(o);
    err_str(": ");
    err_str(what);
    err_end(EXIT_DATA);
}

/* ------------------------------------------------------------------ */
/* Loops and cels */

/* NAGI's set.cel: an object whose new cel would cross the right or top
   edge is moved back inside, and is not stepped next time. */
static void set_cel(struct obj *v, unsigned c)
{
    v->celnum = (unsigned char)c;
    v->cel = VIEW_CEL(v->loopp, c);
    v->w = CEL_W(v->cel);
    v->h = CEL_H(v->cel);
    if (v->x + v->w > GFX_W) {
        v->flags |= O_REPOS;
        v->x = GFX_W - v->w;
    }
    if (v->y - v->h < -1) {
        v->flags |= O_REPOS;
        v->y = v->h - 1;
        if (v->y <= horizon)
            v->y = horizon + 1;
    }
}

static void set_loop(struct obj *v, unsigned l)
{
    v->loop = (unsigned char)l;
    v->loopp = VIEW_LOOP(v->view, l);
    v->cels = VIEW_CELS(v->loopp);
    if (v->celnum >= v->cels)
        v->celnum = 0;
    set_cel(v, v->celnum);
}

/* ------------------------------------------------------------------ */
/* Where an object may stand */

/* Inside the screen and below the horizon */
static int walk_ok(const struct obj *v)
{
    return v->x >= 0 && v->x + v->w <= GFX_W && v->y - v->h >= -1
           && v->y < GFX_H && v->y > horizon;
}

/* Another drawn object across the same x, on the same row, or the two
   having crossed in y since their last steps (NAGI) */
static int contact(const struct obj *v)
{
    unsigned i;

    for (i = 0; i < nobjs; i++) {
        const struct obj *c = &objs[i];

        if (c == v || (c->flags & (O_DRAWN | O_ANIMATE))
                      != (O_DRAWN | O_ANIMATE))
            continue;
        if (v->x + v->w < c->x || c->x + c->w < v->x)
            continue;
        if (v->y == c->y)
            return 1;
        if (v->y > c->y && v->py < c->py)
            return 1;
        if (v->y < c->y && v->py > c->py)
            return 1;
    }
    return 0;
}

/* The object takes its row's priority band, then (unless that is 15)
   its bottom row is checked against the priority screen: 0 (a wall) or
   1 (a block line) under any pixel stops it. For ego, f3 is set if a 2
   (a signal) is under it, and f0 if the whole row is water (3); NAGI
   leaves f0 set when the first pixel stops it. Returns 1 if it may stand
   there. */
static int control_ok(struct obj *v)
{
    int ok = 1, water = 0, signal = 0;

    v->pri = view_band[v->y >= 0 && v->y < GFX_H ? v->y : GFX_H - 1];
    if (v->pri != 15 && v->y >= 0 && v->y < GFX_H) {
        const unsigned char __far *p = gfx_buf + gfx_row[v->y];
        int x;

        water = 1;
        for (x = v->x; x < v->x + v->w; x++) {
            unsigned char c;

            if (x < 0 || x >= GFX_W)
                continue;
            c = (unsigned char)(p[x] & 0xF0);
            if (c == 0x00) {
                ok = 0;
                break;
            }
            if (c != 0x30) {
                water = 0;
                if (c == 0x10) {
                    ok = 0;
                    break;
                }
                if (c == 0x20)
                    signal = 1;
            }
        }
    }
    if (v == objs) {
        flags[F_EGO_SIGNAL] = (unsigned char)signal;
        flags[F_EGO_WATER] = (unsigned char)water;
    }
    return ok;
}

static int can_stand(struct obj *v)
{
    return walk_ok(v) && !contact(v) && control_ok(v);
}

/* Moves an object that cannot stand where it is to a place it can: a
   square spiral of single-pixel steps, one left, one down, two right,
   two up, three left, ... taking the first place found (NAGI). 2.936
   would search for ever if there is none; agi16 stops, with a data
   error, once the spiral has passed every place inside the screen and
   below the horizon (walk_ok), however far from it the object started:
   a spiral of side s reaches at least (s - 1) / 2 pixels each way. */
static int dist(int a, int b)
{
    return a > b ? a - b : b - a;
}

static void find_place(unsigned o)
{
    struct obj *v = &objs[o];
    unsigned dir = 0, count = 1, size = 1, limit;
    int reach, ymin = v->h - 1 > horizon + 1 ? v->h - 1 : horizon + 1;

    if (v->y <= horizon)
        v->y = horizon + 1;
    if (ymin > GFX_H - 1)
        obj_fail(o, "there is nowhere on the screen it can stand");
    reach = dist(v->x, 0);
    if (dist(v->x, GFX_W - v->w) > reach)
        reach = dist(v->x, GFX_W - v->w);
    if (dist(v->y, ymin) > reach)
        reach = dist(v->y, ymin);
    if (dist(v->y, GFX_H - 1) > reach)
        reach = dist(v->y, GFX_H - 1);
    limit = 2 * (unsigned)reach + 3;
    while (!can_stand(v)) {
        switch (dir) {
        case 0: v->x--; break;
        case 1: v->y++; break;
        case 2: v->x++; break;
        default: v->y--; break;
        }
        if (--count == 0) {
            if (dir == 1 || dir == 3)
                size++;
            dir = (dir + 1) & 3;
            count = size;
            if (size > limit)
                obj_fail(o, "there is nowhere on the screen it can stand");
        }
    }
}

/* ------------------------------------------------------------------ */
/* The draw lists */

static int in_list(const struct obj *v, int list)
{
    unsigned want = list == UPDATING ? O_DRAWN | O_UPDATE | O_ANIMATE
                                     : O_DRAWN | O_ANIMATE;

    return (v->flags & (O_DRAWN | O_UPDATE | O_ANIMATE)) == want;
}

/* The entry's rectangle clipped to the game area, as x0..x1 and
   y0..y1 (exclusive); 0 if nothing is left. */
static int clip(const struct entry *e, int *x0, int *x1, int *y0, int *y1)
{
    *x0 = e->x < 0 ? 0 : e->x;
    *x1 = e->x + e->w > GFX_W ? GFX_W : e->x + e->w;
    *y0 = e->top < 0 ? 0 : e->top;
    *y1 = e->top + e->h > GFX_H ? GFX_H : e->top + e->h;
    return *x0 < *x1 && *y0 < *y1;
}

static void mark(const struct entry *e)
{
    int x0, x1, y0, y1;

    if (obj_pic_shown && clip(e, &x0, &x1, &y0, &y1))
        gfx_dirty(x0, y0, x1 - x0, y1 - y0);
}

/* Copies the buffer under the entry into its save area, or back */
static void save(struct entry *e, int back)
{
    int x0, x1, y0, y1, y;
    unsigned w;
    unsigned char __far *s = e->save;

    if (!clip(e, &x0, &x1, &y0, &y1))
        return;
    w = (unsigned)(x1 - x0);
    for (y = y0; y < y1; y++, s += w) {
        unsigned char __far *b = gfx_buf + gfx_row[y] + x0;

        if (back)
            memcpy(b, s, w);
        else
            memcpy(s, b, w);
    }
}

/* Builds and draws a list: the objects that belong in it, by y, then
   object number (NAGI). */
static unsigned char taken[256];

static void draw_list(int list)
{
    unsigned i, n = 0;
    struct entry *l = lists[list];

    for (i = 0; i < nobjs; i++)
        taken[i] = (unsigned char)!in_list(&objs[i], list);
    for (;;) {
        int best = -1;

        for (i = 0; i < nobjs; i++)
            if (!taken[i] && (best < 0 || objs[i].y < objs[best].y))
                best = (int)i;
        if (best < 0)
            break;
        taken[best] = 1;
        {
            struct obj *v = &objs[best];
            struct entry *e = &l[n++];
            unsigned need = (unsigned)v->w * v->h;
            int drawn;

            e->o = (unsigned char)best;
            e->x = v->x;
            e->top = v->y - v->h + 1;
            e->w = v->w;
            e->h = v->h;
            if (need > e->cap) {
                res_free(e->save, e->cap);
                e->save = res_alloc(need, "saved background", best);
                e->cap = need;
            }
            save(e, 0);
            drawn = view_draw(v->cel, CEL_MIRRORED(v->cel, v->loop), v->x,
                              v->y, v->pri);
            if (best == 0)
                flags[F_EGO_HIDDEN] = (unsigned char)!drawn;
            mark(e);
        }
    }
    nlist[list] = n;
}

static void erase_list(int list)
{
    while (nlist[list] != 0) {
        struct entry *e = &lists[list][--nlist[list]];

        save(e, 1);
        mark(e);
    }
    if (shrink[list]) {
        unsigned i;

        for (i = 0; i < nobjs; i++) {
            struct entry *e = &lists[list][i];

            res_free(e->save, e->cap);
            e->save = NULL;
            e->cap = 0;
        }
        shrink[list] = 0;
    }
}

void obj_erase_all(void)
{
    erase_list(UPDATING);
    erase_list(STATIONARY);
}

void obj_draw_all(void)
{
    draw_list(STATIONARY);
    draw_list(UPDATING);
}

/* ------------------------------------------------------------------ */
/* Set-up and the commands */

static void reset(struct obj *v)
{
    v->flags = (unsigned char)((v->flags & ~(O_ANIMATE | O_DRAWN))
                               | O_UPDATE);
    v->view = v->loopp = v->cel = NULL;
    v->step_time = v->step_count = 1;
    v->cycle_time = v->cycle_count = 1;
    v->step_size = 1;
}

void obj_init(void)
{
    unsigned i;

    nobjs = obj_max_animated;
    if (nobjs == 0)
        return;
    objs = res_alloc(nobjs * sizeof(struct obj), "object table", -1);
    memset(objs, 0, nobjs * sizeof(struct obj));
    for (i = 0; i < 2; i++) {
        lists[i] = res_alloc(nobjs * sizeof(struct entry), "draw list", -1);
        memset(lists[i], 0, nobjs * sizeof(struct entry));
    }
    for (i = 0; i < nobjs; i++)
        reset(&objs[i]);
}

/* new.room (NAGI): the objects are forgotten, not erased. Their saved
   backgrounds stay in the lists, and go back on the next erase (usually
   the new room's draw.pic, which then clears the buffer anyway). Ego's
   new place depends on the edge it left by: the top puts it at the
   bottom (y 167), the right at the left (x 0), the bottom at the top (y
   37, below the usual horizon), the left at the right. */
void obj_new_room(void)
{
    unsigned i;

    for (i = 0; i < nobjs; i++)
        reset(&objs[i]);
    shrink[UPDATING] = shrink[STATIONARY] = 1;
    horizon = HORIZON_START;
    vars[V_OBJ] = 0;
    vars[V_OBJ_EDGE] = 0;
    if (nobjs != 0) {
        vars[V_EGO_VIEW] = objs[0].viewnum;
        switch (vars[V_EDGE]) {
        case 1: objs[0].y = GFX_H - 1; break;
        case 2: objs[0].x = 0; break;
        case 3: objs[0].y = HORIZON_START + 1; break;
        case 4: objs[0].x = GFX_W - objs[0].w; break;
        }
    }
    vars[V_EDGE] = 0;
}

void obj_animate(unsigned o)
{
    struct obj *v = &objs[o];

    if (!(v->flags & O_ANIMATE)) {
        v->flags = O_UPDATE | O_CYCLE | O_ANIMATE;
        v->dir = 0;
    }
}

void obj_set_view(unsigned o, unsigned num, const unsigned char *view)
{
    struct obj *v = &objs[o];

    v->view = view;
    v->viewnum = (unsigned char)num;
    v->loops = VIEW_LOOPS(view);
    set_loop(v, v->loop >= v->loops ? 0 : v->loop);
}

void obj_position(unsigned o, unsigned x, unsigned y)
{
    struct obj *v = &objs[o];

    v->x = v->px = (int)x;
    v->y = v->py = (int)y;
}

int obj_draw(unsigned o)
{
    struct obj *v = &objs[o];

    if (v->cel == NULL)
        return 0;
    if (!(v->flags & O_DRAWN)) {
        v->flags |= O_UPDATE;
        find_place(o);
        v->px = v->x;
        v->py = v->y;
        erase_list(UPDATING);
        v->flags |= O_DRAWN;
        draw_list(UPDATING);
    }
    return 1;
}

/* ------------------------------------------------------------------ */
/* Each cycle */

static void check_dir(void)
{
    if (vars[V_EGO_DIR] > 8) {
        err_begin();
        err_str("v6 (ego's direction) is ");
        err_uint(vars[V_EGO_DIR]);
        err_str(", not 0-8");
        err_end(EXIT_DATA);
    }
}

unsigned obj_ego_dir(void)
{
    return nobjs != 0 ? objs[0].dir : 0;
}

void obj_cycle_before(void)
{
    check_dir();
    if (nobjs != 0)
        objs[0].dir = vars[V_EGO_DIR];
}

/* One step for each updating object whose step time has come: moved by
   its step size in its direction (unless set.cel moved it); kept inside
   the screen and below the horizon, which records the edge it met (1
   top or horizon, 2 right, 3 bottom, 4 left) in v2 for ego, or v4 and v5
   for another; and if it then touches another object or cannot stand on
   the priority screen, put back where it was, with no edge, and placed
   (NAGI). */
static void step_all(void)
{
    unsigned i;

    vars[V_OBJ_EDGE] = 0;
    vars[V_OBJ] = 0;
    vars[V_EDGE] = 0;
    for (i = 0; i < nobjs; i++) {
        struct obj *v = &objs[i];
        int ox, oy;
        unsigned char edge = 0;

        if (!in_list(v, UPDATING))
            continue;
        if (v->step_count > 1) {
            v->step_count--;
            continue;
        }
        v->step_count = v->step_time;
        ox = v->x;
        oy = v->y;
        if (!(v->flags & O_REPOS)) {
            v->x += v->step_size * dx[v->dir];
            v->y += v->step_size * dy[v->dir];
        }
        if (v->x < 0) {
            v->x = 0;
            edge = 4;
        } else if (v->x + v->w > GFX_W) {
            v->x = GFX_W - v->w;
            edge = 2;
        }
        if (v->y - v->h < -1) {
            v->y = v->h - 1;
            edge = 1;
        } else if (v->y > GFX_H - 1) {
            v->y = GFX_H - 1;
            edge = 3;
        } else if (v->y <= horizon) {
            v->y = horizon + 1;
            edge = 1;
        }
        if (contact(v) || !control_ok(v)) {
            v->x = ox;
            v->y = oy;
            edge = 0;
            find_place(i);
        }
        if (edge != 0) {
            if (i == 0) {
                vars[V_EDGE] = edge;
            } else {
                vars[V_OBJ] = (unsigned char)i;
                vars[V_OBJ_EDGE] = edge;
            }
        }
        v->flags &= ~O_REPOS;
    }
}

/* The rest of the cycle (NAGI): each updating object's loop follows its
   direction, at a step; its cel advances when its cycle time comes; then
   the updating objects are erased, stepped and drawn again. */
void obj_cycle_after(void)
{
    unsigned i;
    int touched = 0;

    check_dir();
    if (nobjs == 0)
        return;
    objs[0].dir = vars[V_EGO_DIR];
    for (i = 0; i < nobjs; i++) {
        struct obj *v = &objs[i];
        unsigned char nl = KEEP;

        if (!in_list(v, UPDATING))
            continue;
        touched = 1;
        if (v->loops == 2 || v->loops == 3)
            nl = loop_small[v->dir];
        else if (v->loops == 4)
            nl = loop_large[v->dir];
        if (v->step_count == 1 && nl != KEEP && v->loop != nl)
            set_loop(v, nl);
        if ((v->flags & O_CYCLE) && v->cycle_count != 0
            && --v->cycle_count == 0) {
            set_cel(v, v->celnum + 1u >= v->cels ? 0 : v->celnum + 1u);
            v->cycle_count = v->cycle_time;
        }
    }
    if (!touched)
        return;
    erase_list(UPDATING);
    step_all();
    draw_list(UPDATING);
    /* Where each step started, for contact() (NAGI) */
    for (i = 0; i < nobjs; i++) {
        struct obj *v = &objs[i];

        if (in_list(v, UPDATING) && v->step_count == v->step_time) {
            v->px = v->x;
            v->py = v->y;
        }
    }
}

/* ------------------------------------------------------------------ */
/* The dump */

unsigned obj_count(void)
{
    return nobjs;
}

/* 0 number, 1 view, 2 loop, 3 cel, 4-5 x, 6-7 y (signed), 8 priority,
   9 direction, 10 motion (0: normal), 11 step size, 12 step time, 13
   cycle time, 14 flags (bit 0 animated, 1 drawn, 2 updating, 3
   cycling), 15 zero */
void obj_record(unsigned o, unsigned char *b)
{
    const struct obj *v = &objs[o];

    memset(b, 0, OBJ_RECORD);
    b[0] = (unsigned char)o;
    b[1] = v->viewnum;
    b[2] = v->loop;
    b[3] = v->celnum;
    b[4] = (unsigned char)v->x;
    b[5] = (unsigned char)((unsigned)v->x >> 8);
    b[6] = (unsigned char)v->y;
    b[7] = (unsigned char)((unsigned)v->y >> 8);
    b[8] = v->pri;
    b[9] = v->dir;
    b[11] = v->step_size;
    b[12] = v->step_time;
    b[13] = v->cycle_time;
    b[14] = (unsigned char)(((v->flags & O_ANIMATE) ? 1 : 0)
                            | ((v->flags & O_DRAWN) ? 2 : 0)
                            | ((v->flags & O_UPDATE) ? 4 : 0)
                            | ((v->flags & O_CYCLE) ? 8 : 0));
}

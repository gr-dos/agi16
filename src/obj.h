/*
 * obj.h - animated objects (docs/ARCHITECTURE.md, "obj" and "Compositing
 * and buffer ownership")
 *
 * Behaviour follows the AGI Specs and NAGI as a behavioural reference
 * (LICENSE-PROVENANCE.md); each point taken from NAGI is marked in
 * obj.c and is to be confirmed against 2.936.
 */

#ifndef AGI16_OBJ_H
#define AGI16_OBJ_H

/* Allocates the object table (OBJECT's animated object count) and the
   two draw lists, and sets every object as new.room does. */
void obj_init(void);

/* new.room's part (obj.c): every object forgotten (not erased), the
   horizon back at 36, ego placed at the edge opposite the one it left
   by (v2), v2, v4 and v5 cleared, v16 ego's view. Call after the room
   variables are set, before anything is drawn. */
void obj_new_room(void);

/* The commands. view is the loaded view resource for set.view. */
void obj_animate(unsigned o);
void obj_set_view(unsigned o, unsigned num, const unsigned char *view);
void obj_position(unsigned o, unsigned x, unsigned y);
/* Returns 0 if the object has no view (the caller reports it). */
int obj_draw(unsigned o);

/* Erase every drawn object (both lists, newest first), and draw them
   again: around a change to the picture (draw.pic). */
void obj_erase_all(void);
void obj_draw_all(void);

/* Whether the picture in the buffer has been shown: draw.pic clears it,
   show.pic sets it. While it is clear, object changes are not marked
   for the screen (NAGI). */
extern int obj_pic_shown;

/* The main loop around logic 0 (ARCHITECTURE.md, "Main loop"): before,
   ego takes its direction from v6; after, again, then the objects are
   moved, cycled and redrawn. */
void obj_cycle_before(void);

/* Ego's direction as the objects have it (0 with no objects) */
unsigned obj_ego_dir(void);
void obj_cycle_after(void);

/* The dump's OBJS section (docs/ARCHITECTURE.md, "Logical dumps"):
   OBJ_RECORD bytes for each object, from n = 0. */
#define OBJ_RECORD 16
unsigned obj_count(void);
void obj_record(unsigned o, unsigned char *b);

#endif

/*
 * res.h - game files and resources (docs/ARCHITECTURE.md, "res" and
 * "Malformed input"; docs/COVERAGE.md for the formats)
 *
 * Every offset and length read from a game file is checked before it is
 * used. A failed check is a data error: agi16 exits with EXIT_DATA and a
 * message naming the file or resource.
 */

#ifndef AGI16_RES_H
#define AGI16_RES_H

/* Resource kinds, in the order of their directory files */
#define RES_LOGIC    0
#define RES_PICTURE  1
#define RES_VIEW     2
#define RES_SOUND    3
#define RES_KINDS    4

/* Opens the game in dir (NULL for the current directory): reads the four
   directory files, checks that every volume file they name exists, and
   reads, decrypts and checks OBJECT and WORDS.TOK. */
void res_init(const char *dir);

/* The number of entries in a kind's directory file (0-256), and whether
   entry num names a resource. */
unsigned res_count(int kind);
int res_exists(int kind, unsigned num);

/* Loads resource num of a kind from its volume file into a new block of
   exactly its length, which is stored in *len. A logic's messages are
   decrypted and checked. Free it with res_free(p, *len). */
unsigned char *res_load(int kind, unsigned num, unsigned *len);

/* "logic", "picture", "view" or "sound" */
const char *res_kind_name(int kind);

/* OBJECT, decrypted (COVERAGE.md): the inventory items and the size of
   the animated object table. */
extern unsigned obj_items;
extern unsigned obj_max_animated;

/* WORDS.TOK: the number of words. */
extern unsigned words_count;

#endif

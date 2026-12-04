/*
 * res.c - game files and resources (res.h)
 */

#include <string.h>

#include "agi16.h"
#include "dosio.h"
#include "heap.h"
#include "res.h"

#define DIR_MAX     256             /* entries in a directory file */
#define VOL_MAX     16              /* the volume nibble: VOL.0-VOL.15 */
#define WORDS_INDEX 52              /* 26 big-endian letter offsets */

static const char *const dir_names[RES_KINDS] = {
    "LOGDIR", "PICDIR", "VIEWDIR", "SNDDIR"
};
static const char *const kind_names[RES_KINDS] = {
    "logic", "picture", "view", "sound"
};

/* The game directory, ending in a separator unless it is empty. */
static char prefix[68];
/* A file's path: the prefix and an 8.3 name. */
static char path[68 + 13];

static unsigned char *dirs[RES_KINDS];   /* the directory files, as read */
static unsigned dir_len[RES_KINDS];

static unsigned long vol_size[VOL_MAX];
static unsigned vol_present;            /* bit n: VOL.n exists */

static unsigned char *object;           /* OBJECT, decrypted */
static unsigned object_len;
unsigned obj_items;
unsigned obj_max_animated;

static unsigned char *words;            /* WORDS.TOK, as read */
static unsigned words_len;
unsigned words_count;

static const char avis[] = "Avis Durgan";

const char *res_kind_name(int kind)
{
    return kind_names[kind];
}

/* Sets path to the game directory's file name, and returns it. */
static const char *game_path(const char *name)
{
    strcpy(path, prefix);
    strcat(path, name);
    return path;
}

static const char *vol_path(unsigned vol)
{
    char name[7];

    strcpy(name, "VOL.");
    if (vol >= 10) {
        name[4] = '1';
        name[5] = (char)('0' + vol - 10);
        name[6] = '\0';
    } else {
        name[4] = (char)('0' + vol);
        name[5] = '\0';
    }
    return game_path(name);
}

/* "agi16: FILE: MSG" and exit with a data error. */
static void file_error(const char *file, const char *msg)
{
    err_begin();
    err_str(file);
    err_str(": ");
    err_str(msg);
    err_end(EXIT_DATA);
}

/* Starts "agi16: logic 3: " for a data error about a resource. */
static void res_error(int kind, unsigned num)
{
    err_begin();
    err_str(kind_names[kind]);
    err_str(" ");
    err_uint(num);
    err_str(": ");
}

/* Reads the whole of the game file name into a new block, or returns
   NULL (*len 0) if required is 0 and it does not exist. */
static unsigned char *read_file(const char *name, unsigned max,
                                unsigned *len, int required)
{
    unsigned long size;
    unsigned char *p;
    int h;

    game_path(name);
    h = dosio_open(path);
    if (h < 0) {
        if (!required) {
            *len = 0;
            return NULL;
        }
        file_error(path, "not found (is this an AGI v2 game directory?)");
    }
    size = dosio_size(h, path);
    if (size > max) {
        err_begin();
        err_str(path);
        err_str(": ");
        err_uint(size);
        err_str(" bytes, larger than ");
        err_uint(max);
        err_end(EXIT_DATA);
    }
    *len = (unsigned)size;
    p = res_alloc(*len, name, -1);
    if (dosio_read(h, p, *len, path) != *len)
        file_error(path, "shorter than its size");
    dosio_close(h, path);
    return p;
}

static void decrypt(unsigned char *p, unsigned n)
{
    unsigned i, k = 0;

    for (i = 0; i < n; i++) {
        p[i] ^= (unsigned char)avis[k];
        if (++k == sizeof avis - 1)
            k = 0;
    }
}

/* The volume and offset of a directory entry, or 0 if it is absent. */
static int dir_entry(int kind, unsigned num, unsigned *vol,
                     unsigned long *off)
{
    const unsigned char *e;

    if (num >= dir_len[kind] / 3)
        return 0;
    e = dirs[kind] + num * 3;
    if (e[0] == 0xFF && e[1] == 0xFF && e[2] == 0xFF)
        return 0;
    *vol = e[0] >> 4;
    *off = ((unsigned long)(e[0] & 0x0F) << 16) | ((unsigned)e[1] << 8) | e[2];
    return 1;
}

static void read_dirs(void)
{
    int kind;

    for (kind = 0; kind < RES_KINDS; kind++) {
        unsigned num;

        dirs[kind] = read_file(dir_names[kind], DIR_MAX * 3, &dir_len[kind], 1);
        if (dir_len[kind] % 3 != 0) {
            err_begin();
            err_str(path);
            err_str(": length ");
            err_uint(dir_len[kind]);
            err_str(" is not a multiple of 3");
            err_end(EXIT_DATA);
        }
        for (num = 0; num < dir_len[kind] / 3; num++) {
            unsigned vol;
            unsigned long off;

            if (dir_entry(kind, num, &vol, &off))
                vol_present |= 1u << vol;   /* needed; checked below */
        }
    }
}

/* Every volume a directory names must exist. */
static void check_vols(void)
{
    unsigned needed = vol_present, vol;

    vol_present = 0;
    for (vol = 0; vol < VOL_MAX; vol++) {
        int h;

        if (!(needed & (1u << vol)))
            continue;
        h = dosio_open(vol_path(vol));
        if (h < 0)
            file_error(path, "not found, but a directory file names it");
        vol_size[vol] = dosio_size(h, path);
        dosio_close(h, path);
        vol_present |= 1u << vol;
    }
}

/* Returns the length of the NUL-terminated string at p[from], which
   must end before p[end]; or -1. */
static long str_within(const unsigned char *p, unsigned from, unsigned end)
{
    unsigned i;

    for (i = from; i < end; i++)
        if (p[i] == '\0')
            return (long)(i - from);
    return -1;
}

/*
 * OBJECT, decrypted: a 16-bit offset of the name area (relative to byte
 * 3), the animated object count, then 3-byte items (a 16-bit name
 * offset, relative to byte 3, and the starting room), then the names.
 * Each name must be in the name area, not the item table.
 */
static void read_object(void)
{
    unsigned names, i;

    object = read_file("OBJECT", RES_MAX, &object_len, 1);
    decrypt(object, object_len);
    if (object_len < 3)
        file_error(path, "shorter than its 3-byte header");
    names = object[0] | ((unsigned)object[1] << 8);
    obj_max_animated = object[2];
    if (names % 3 != 0 || names > object_len - 3)
        file_error(path, "the item table is not within the file");
    obj_items = names / 3;
    for (i = 0; i < obj_items; i++) {
        const unsigned char *item = object + 3 + i * 3;
        unsigned name = item[0] | ((unsigned)item[1] << 8);

        if (name < names || name > object_len - 3 ||
            str_within(object, 3 + name, object_len) < 0) {
            err_begin();
            err_str(path);
            err_str(": item ");
            err_uint(i);
            err_str(": the name is not within the file");
            err_end(EXIT_DATA);
        }
    }
}

/*
 * WORDS.TOK: 26 big-endian offsets, one per letter (0 for none), then
 * the words, sorted. Each word is a count of characters shared with the
 * word before, the rest of its characters XOR 7Fh with bit 7 set on the
 * last, and a big-endian word number. The words run to the end of the
 * file, which may have up to 3 bytes of padding after the last one.
 *
 * Every word is decoded. Its first character must be a letter, at most
 * WORD_MAX characters long, and share no more characters than the word
 * before has. The first word of each letter must be where that letter's
 * offset points, the letters must come in order, and every non-zero
 * offset must be the start of its letter's first word.
 */
#define WORD_MAX 64

/* "agi16: PATH: WHAT N PROBLEM" */
static void words_error(const char *what, unsigned n, const char *problem)
{
    err_begin();
    err_str(path);
    err_str(": ");
    err_str(what);
    err_uint(n);
    err_str(problem);
    err_end(EXIT_DATA);
}

static void read_words(void)
{
    unsigned index[26];
    unsigned i, pos, first = 0, len = 0;
    int letter = -1;            /* the current word's first letter */
    unsigned long found_bits = 0;
    char word[WORD_MAX];

    words = read_file("WORDS.TOK", RES_MAX, &words_len, 1);
    if (words_len < WORDS_INDEX)
        file_error(path, "shorter than its 52-byte index");
    for (i = 0; i < 26; i++) {
        index[i] = ((unsigned)words[i * 2] << 8) | words[i * 2 + 1];
        if (index[i] == 0)
            continue;
        if (index[i] < WORDS_INDEX || index[i] >= words_len)
            words_error("the offset of letter ", i, " is not within the file");
        if (first == 0 || index[i] < first)
            first = index[i];
    }
    words_count = 0;
    for (pos = first; first != 0 && words_len - pos >= 4; ) {
        unsigned start = pos, keep = words[pos++];
        int c;

        if (keep > len)
            words_error("word ", words_count,
                        " shares more characters than the word before");
        len = keep;
        do {
            if (pos >= words_len - 2)
                words_error("word ", words_count,
                            " runs past the end of the file");
            if (len == WORD_MAX)
                words_error("word ", words_count, " is longer than 64 characters");
            word[len++] = (char)((words[pos] & 0x7F) ^ 0x7F);
        } while (!(words[pos++] & 0x80));
        pos += 2;               /* the word number */

        c = word[0] - 'a';
        if (c < 0 || c >= 26)
            words_error("word ", words_count, " does not start with a letter");
        if (c != letter) {
            /* The first word of a letter: where its offset points, and
               after the letters before it. */
            if (c < letter || keep != 0 || index[c] != start)
                words_error("word ", words_count,
                            " is not where its letter's offset points");
            letter = c;
            found_bits |= 1ul << c;
        }
        words_count++;
    }
    for (i = 0; i < 26; i++)
        if (index[i] != 0 && !(found_bits & (1ul << i)))
            words_error("the offset of letter ", i,
                        " is not the start of a word of that letter");
}

void res_init(const char *dir)
{
    prefix[0] = '\0';
    if (dir != NULL && dir[0] != '\0') {
        size_t n = strlen(dir);

        if (n > sizeof prefix - 2) {
            err_begin();
            err_str("directory name too long: ");
            err_str(dir);
            err_end(EXIT_USAGE);
        }
        strcpy(prefix, dir);
        if (dir[n - 1] != '\\' && dir[n - 1] != '/' && dir[n - 1] != ':')
            strcat(prefix, "\\");
    }
    read_dirs();
    check_vols();
    read_object();
    read_words();
}

unsigned res_count(int kind)
{
    return dir_len[kind] / 3;
}

int res_exists(int kind, unsigned num)
{
    unsigned vol;
    unsigned long off;

    return dir_entry(kind, num, &vol, &off);
}

/*
 * A logic: a 16-bit bytecode length, the bytecode, then the messages: a
 * count, a 16-bit offset of the end of the messages, and a 16-bit offset
 * for each message (0 for none). The offsets are relative to the byte
 * after the count. The text after the offsets is encrypted with "Avis
 * Durgan". The bytecode itself is checked by the logic module.
 */
static void check_logic(unsigned char *p, unsigned len, unsigned num)
{
    unsigned code, base, count, end, text, i;

    if (len < 2)
        goto short_logic;
    code = p[0] | ((unsigned)p[1] << 8);
    if (code > len - 2 || len - 2 - code < 3)
        goto short_logic;
    base = 2 + code + 1;                /* offsets are relative to this */
    count = p[base - 1];
    end = p[base] | ((unsigned)p[base + 1] << 8);
    text = 2 + 2 * count;               /* the text, relative to base */
    if (end > len - base || text > end) {
        res_error(RES_LOGIC, num);
        err_str("the message table is not within the resource");
        err_end(EXIT_DATA);
    }
    decrypt(p + base + text, end - text);
    for (i = 0; i < count; i++) {
        unsigned off = p[base + 2 + i * 2] | ((unsigned)p[base + 3 + i * 2] << 8);

        if (off == 0)
            continue;
        if (off < text || off >= end ||
            str_within(p + base, off, end) < 0) {
            res_error(RES_LOGIC, num);
            err_str("message ");
            err_uint(i + 1);
            err_str(" is not within the message text, or not terminated");
            err_end(EXIT_DATA);
        }
    }
    return;

short_logic:
    res_error(RES_LOGIC, num);
    err_str("the bytecode length is not within the resource");
    err_end(EXIT_DATA);
}

unsigned char *res_load(int kind, unsigned num, unsigned *len)
{
    unsigned char hdr[5], *p;
    unsigned vol;
    unsigned long off;
    int h;

    if (!dir_entry(kind, num, &vol, &off)) {
        res_error(kind, num);
        err_str("not in ");
        err_str(dir_names[kind]);
        err_end(EXIT_DATA);
    }
    vol_path(vol);
    if (off + 5 > vol_size[vol]) {
        res_error(kind, num);
        err_str(path);
        err_str(" offset ");
        err_uint(off);
        err_str(" is past the end of the file");
        err_end(EXIT_DATA);
    }
    h = dosio_open(path);
    if (h < 0)
        file_error(path, "not found");
    dosio_seek(h, off, path);
    if (dosio_read(h, hdr, 5, path) != 5 ||
        hdr[0] != 0x12 || hdr[1] != 0x34 || hdr[2] != vol) {
        res_error(kind, num);
        err_str("no resource header at ");
        err_str(path);
        err_str(" offset ");
        err_uint(off);
        err_end(EXIT_DATA);
    }
    *len = hdr[3] | ((unsigned)hdr[4] << 8);
    if (*len > RES_MAX) {
        res_error(kind, num);
        err_uint(*len);
        err_str(" bytes, larger than ");
        err_uint(RES_MAX);
        err_end(EXIT_DATA);
    }
    if (off + 5 + *len > vol_size[vol]) {
        res_error(kind, num);
        err_uint(*len);
        err_str(" bytes at ");
        err_str(path);
        err_str(" offset ");
        err_uint(off);
        err_str(" run past the end of the file");
        err_end(EXIT_DATA);
    }
    p = res_alloc(*len, kind_names[kind], (int)num);
    if (dosio_read(h, p, *len, path) != *len)
        file_error(path, "shorter than its size");
    dosio_close(h, path);
    if (kind == RES_LOGIC)
        check_logic(p, *len, num);
    return p;
}

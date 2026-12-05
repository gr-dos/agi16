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
 *
 * The sound section comes with that module. A reader skips
 * sections it does not know, by their lengths.
 */

#include <string.h>

#include "agi16.h"
#include "debug.h"
#include "dosio.h"
#include "gfx.h"
#include "obj.h"
#include "state.h"

const char *debug_dump_path;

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
    unsigned char b[14], bits[FLAGS / 8];
    unsigned i;
    int h = dosio_create(path);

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
    dosio_close(h, path);
}

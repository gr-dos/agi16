/*
 * debug.h - test-only output: the logical dump (docs/ARCHITECTURE.md,
 * "Logical dumps")
 */

#ifndef AGI16_DEBUG_H
#define AGI16_DEBUG_H

/* /dump:FILE: written at the end of the run; NULL for none. */
extern const char *debug_dump_path;

/* Writes a logical dump of the state at cycle to path. */
void debug_dump(const char *path, unsigned long cycle);

#endif

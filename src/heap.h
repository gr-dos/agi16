/*
 * heap.h - the resource heap (docs/MEMORY.md, "Resource heap policy")
 *
 * One allocator, libc16's far heap, with accounting. A failed allocation
 * is fatal: agi16 exits with EXIT_NOMEM, naming what it was for.
 */

#ifndef AGI16_HEAP_H
#define AGI16_HEAP_H

/* The largest single allocation: libc16's far heap limit
   (docs/MEMORY.md, "Largest allocation"). */
#define RES_MAX 65530u

/* Allocates size bytes for what (for example "logic") and num (or -1
   for none), which name it if memory runs out. size must be at most
   RES_MAX. The block lies within one segment: its offset plus size is
   at most 10000h (libc16's far heap, docs/spec/heap.md, "Compact and
   large models"), so code that steps through it may move the offset
   alone, as the sound handler does (src/int8.asm). */
void *res_alloc(unsigned size, const char *what, int num);

/* Frees p, which res_alloc gave for size bytes. NULL does nothing. */
void res_free(void *p, unsigned size);

/* Bytes allocated now, and the most there have been at once. */
extern unsigned long heap_used, heap_peak;

/* The free memory the heap could still give, in total and as one block
   (show.mem, and the out-of-memory message). */
void heap_free_space(unsigned long *total, unsigned *largest);

#endif

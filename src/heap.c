/*
 * heap.c - the resource heap (heap.h)
 */

#include <stdlib.h>

#include "agi16.h"
#include "heap.h"

unsigned long heap_used, heap_peak;

/* The largest block malloc can give now, found by bisection. */
static unsigned largest_block(void)
{
    unsigned lo = 0, hi = RES_MAX;

    while (lo < hi) {
        unsigned mid = lo + (hi - lo + 1) / 2;
        void *p = malloc(mid);

        if (p != NULL) {
            free(p);
            lo = mid;
        } else {
            hi = mid - 1;
        }
    }
    return lo;
}

/* Up to this many blocks are taken to measure the total; past that the
   total is a lower bound (each is up to 65,530 bytes, so 16 cover more
   than conventional memory). */
#define PROBE_BLOCKS 16

void heap_free_space(unsigned long *total, unsigned *largest)
{
    void *held[PROBE_BLOCKS];
    unsigned n = 0, size;

    *total = 0;
    *largest = largest_block();
    size = *largest;
    while (size != 0 && n < PROBE_BLOCKS) {
        held[n] = malloc(size);
        if (held[n] == NULL)
            break;
        n++;
        *total += size;
        size = largest_block();
    }
    while (n > 0)
        free(held[--n]);
}

void *res_alloc(unsigned size, const char *what, int num)
{
    void *p = NULL;

    if (size <= RES_MAX)
        p = malloc(size);
    if (p == NULL) {
        unsigned long total;
        unsigned largest;

        heap_free_space(&total, &largest);
        err_begin();
        err_str(what);
        if (num >= 0) {
            err_str(" ");
            err_uint((unsigned)num);
        }
        err_str(": out of memory for ");
        err_uint(size);
        err_str(" bytes (");
        err_uint(total);
        err_str(" free, the largest block ");
        err_uint(largest);
        err_str(")");
        err_end(EXIT_NOMEM);
    }
    heap_used += size;
    if (heap_used > heap_peak)
        heap_peak = heap_used;
    return p;
}

void res_free(void *p, unsigned size)
{
    if (p == NULL)
        return;
    free(p);
    heap_used -= size;
}

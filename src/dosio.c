/*
 * dosio.c - the only gateway for DOS file I/O (dosio.h)
 *
 * DOS 2.x does not report a critical error that the handler answers with
 * Ignore: the call can return success, a full count and garbage. So no
 * DOS result is trusted after a critical error, on any version
 * (docs/HARDWARE.md, "Critical errors").
 */

#include <stdio.h>
#include <stdlib.h>
#include <dos.h>
#include <fcntl.h>
#include <libc16.h>

#include "agi16.h"
#include "dosio.h"
#include "int21cnt.h"

/* What the INT 24h handler recorded. */
static volatile struct {
    unsigned char pending;      /* set by the handler */
    unsigned char code;         /* DI's low byte: the error code */
    unsigned char flags;        /* AH: the area and the actions allowed */
    unsigned char drive;        /* AL, for a disk */
} crit;

static unsigned char dos_major;

/* AH's bits saying which answers DOS 3.0 and later allow (Abort always) */
#define CRIT_IGNORE_OK 0x20
#define CRIT_RETRY_OK  0x10
#define CRIT_FAIL_OK   0x08

unsigned dosio_fault_read, dosio_fault_write, dosio_fault_full,
         dosio_fault_close;
static unsigned reads, writes, fulls, closes;
/* The files dosio_create opened and dosio_close has not closed, a bit
   for each handle (a DOS handle is below 256), for /fault:close: a dump
   file stays open across the captures written meanwhile. */
static unsigned char created[256 / 8];

/* DOS's critical error codes 00h-0Ch (Ralf Brown's Interrupt List,
   INT 24h). */
static const char *const crit_names[] = {
    "write-protected disk", "unknown unit", "drive not ready",
    "unknown command", "data error (CRC)", "bad request length",
    "seek error", "unknown media type", "sector not found",
    "printer out of paper", "write fault", "read fault",
    "general failure"
};

/*
 * The INT 24h handler, called by libc16's _harderr thunk with DS set to
 * DGROUP, on the thunk's own stack. It makes no DOS calls at all, and
 * never returns Retry (nobody can fix the drive, and it could loop).
 *
 * DOS 2.x has no Fail and allows every other answer, so it is told to
 * Ignore, and dosio does not trust the result. DOS 3.0 and later say in
 * AH which answers they allow, and turn a Fail that is not allowed into
 * Abort (Ralf Brown's Interrupt List, INT 24h). So the handler answers
 * Fail if allowed, else Ignore if allowed. If neither is, only Retry and
 * Abort remain: DOS will end agi16 as INT 21h 4Ch does, without running
 * its atexit handlers, so the handler puts the machine back itself
 * (machine_restore() makes no DOS call) before answering Abort.
 */
static int __cdecl __far crit_handler(unsigned deverror, unsigned errcode,
                                      unsigned __far *devhdr)
{
    (void)devhdr;
    crit.code = (unsigned char)errcode;
    crit.flags = (unsigned char)(deverror >> 8);
    crit.drive = (unsigned char)deverror;
    crit.pending = 1;
    if (dos_major < 3)
        return _HARDERR_IGNORE;
    if (crit.flags & CRIT_FAIL_OK)
        return _HARDERR_FAIL;
    if (crit.flags & CRIT_IGNORE_OK)
        return _HARDERR_IGNORE;
    machine_restore();
    return _HARDERR_ABORT;
}

void dosio_init(void)
{
    union REGS r;

    r.x.ax = 0x3000;
    intdos(&r, &r);
    dos_major = r.h.al;
    _harderr(crit_handler);
}

/* Exits with a data error if the last DOS call met a critical error, or
   returned the DOS error err (non-zero). doing is "opening", "reading"
   and so on. */
static void check(unsigned err, const char *path, const char *doing)
{
    if (crit.pending) {
        err_begin();
        err_str(path);
        err_str(": ");
        if (crit.code < sizeof crit_names / sizeof crit_names[0])
            err_str(crit_names[crit.code]);
        else
            err_str("unknown error");
        err_str(" (critical error ");
        err_hex(crit.code, 2);
        err_str(") while ");
        err_str(doing);
        err_end(EXIT_DATA);
    }
    if (err != 0) {
        err_begin();
        err_str(path);
        err_str(": DOS error ");
        err_uint(err);
        err_str(" while ");
        err_str(doing);
        err_end(EXIT_DATA);
    }
}

int dosio_open(const char *path)
{
    unsigned err;
    int h;

    crit.pending = 0;
    err = _dos_open(path, O_RDONLY, &h);
    if (!crit.pending && (err == 2 || err == 3))
        return -1;      /* file or path not found */
    check(err, path, "opening");
    return h;
}

unsigned dosio_read(int h, void __far *buf, unsigned n, const char *path)
{
    unsigned err, got = 0;

    crit.pending = 0;
    if (dosio_fault_read != 0 && ++reads == dosio_fault_read) {
        /* As after an ignored critical error under DOS 2.x: success, a
           full count and garbage. */
        unsigned char __far *p = buf;
        unsigned i;

        for (i = 0; i < n; i++)
            p[i] = 0xA5;
        got = n;
        err = 0;
        crit.code = 0x0B;
        crit.flags = 0;
        crit.drive = 0;
        crit.pending = 1;
    } else {
        err = _dos_read(h, buf, n, &got);
    }
    check(err, path, "reading");
    return got;
}

int dosio_create(const char *path)
{
    unsigned err;
    int h;

    crit.pending = 0;
    err = _dos_creat(path, 0, &h);
    check(err, path, "creating");
    if ((unsigned)h < 256)
        created[h / 8] |= (unsigned char)(1 << (h % 8));
    return h;
}

void dosio_write(int h, const void __far *buf, unsigned n, const char *path)
{
    unsigned err, done = 0;

    crit.pending = 0;
    err = _dos_write(h, buf, n, &done);
    if (dosio_fault_write != 0 && ++writes == dosio_fault_write) {
        /* As after an ignored critical error under DOS 2.x: success and
           a full count */
        crit.code = 0x0A;               /* write fault */
        crit.flags = 0x01;              /* a write */
        crit.drive = 0;
        crit.pending = 1;
    }
    if (dosio_fault_full != 0 && ++fulls == dosio_fault_full)
        done = n / 2;                   /* as when the disk fills */
    check(err, path, "writing");
    if (done != n) {
        err_begin();
        err_str(path);
        err_str(": the disk is full");
        err_end(EXIT_DATA);
    }
}

/* INT 21h function 42h, method AL, offset off. Returns the new position. */
static unsigned long lseek_dos(int h, unsigned long off, unsigned char method,
                               const char *path)
{
    union REGS r;

    crit.pending = 0;
    r.h.ah = 0x42;
    r.h.al = method;
    r.x.bx = (unsigned)h;
    r.x.cx = (unsigned)(off >> 16);
    r.x.dx = (unsigned)off;
    intdos(&r, &r);
    check(r.x.cflag ? r.x.ax : 0, path, "seeking");
    return ((unsigned long)r.x.dx << 16) | r.x.ax;
}

void dosio_seek(int h, unsigned long off, const char *path)
{
    lseek_dos(h, off, 0, path);
}

unsigned long dosio_size(int h, const char *path)
{
    unsigned long size = lseek_dos(h, 0, 2, path);

    lseek_dos(h, 0, 0, path);
    return size;
}

void dosio_close(int h, const char *path)
{
    unsigned err;

    crit.pending = 0;
    err = _dos_close(h);
    if ((unsigned)h < 256 && (created[h / 8] & (1 << (h % 8)))) {
        created[h / 8] &= (unsigned char)~(1 << (h % 8));
        if (dosio_fault_close != 0 && ++closes == dosio_fault_close)
            err = 6;                    /* invalid handle */
    }
    check(err, path, "closing");
}

static void put(const char *label, unsigned long n)
{
    char buf[12];

    fputs(label, stdout);
    fputs(libc16_ultoa(n, buf, 10), stdout);
    fputs("\n", stdout);
}

/*
 * /int24test: issue INT 24h as DOS would for "drive not ready" reading
 * drive B:, with the flags ah, and report what the handler returned and
 * recorded, how many INT 21h calls it made (which must be none), and
 * what is left in machine_changed (the caller has installed the timer).
 */
void dosio_int24test(unsigned char ah)
{
    union REGS r;
    unsigned calls;

    crit.pending = 0;
    r.h.ah = ah;                /* a read of the DOS area, and the answers */
    r.h.al = 0x01;              /* B: */
    r.x.di = 0x0002;            /* drive not ready */
    cnt21_start();
    int86(0x24, &r, &r);
    calls = cnt21_stop();
    put("action: ", r.h.al);
    put("code: ", crit.code);
    put("drive: ", crit.drive);
    put("pending: ", crit.pending);
    put("DOS calls: ", calls);
    put("machine changed: ", machine_changed);
    exit(EXIT_OK);
}

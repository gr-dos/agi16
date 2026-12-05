/*
 * dosio.h - the only gateway for DOS file I/O, and the critical-error
 * (INT 24h) handler (docs/HARDWARE.md, "Critical errors")
 *
 * Every call clears the critical-error record first and checks it after
 * DOS returns. If a critical error happened, the call has failed whatever
 * DOS reported, and agi16 exits with a data error naming the file. Any
 * other DOS error is also fatal, except "not found" from dosio_open.
 * `make check` fails if a file outside dosio.c does file I/O.
 */

#ifndef AGI16_DOSIO_H
#define AGI16_DOSIO_H

/* Installs the INT 24h handler and reads the DOS version. Call once,
   before any other dosio function. */
void dosio_init(void);

/* Opens path for reading. Returns the handle, or -1 if the file or its
   directory does not exist. */
int dosio_open(const char *path);

/* Reads up to n bytes into buf. Returns the number read (less than n
   only at the end of the file). */
unsigned dosio_read(int h, void __far *buf, unsigned n, const char *path);

/* Moves the file pointer to off from the start of the file. */
void dosio_seek(int h, unsigned long off, const char *path);

/* The length of the file. Leaves the file pointer at the start. */
unsigned long dosio_size(int h, const char *path);

void dosio_close(int h, const char *path);

/* Creates path (or truncates it) for writing. Returns the handle. */
int dosio_create(const char *path);

/* Writes n bytes from buf. Writing fewer (a full disk) is an error. */
void dosio_write(int h, const void __far *buf, unsigned n, const char *path);

/* Test switches (docs/ARCHITECTURE.md, "Switches") */
extern unsigned dosio_fault_read;   /* /fault:read:N; 0 = none */
/* /fault:write:N: the Nth write meets a critical error (as /fault:read)
   /fault:full:N: the Nth write writes half its bytes (a full disk)
   /fault:close:N: the Nth close of a created file fails (DOS error 6),
   counting every created file, however many are open at once */
extern unsigned dosio_fault_write, dosio_fault_full, dosio_fault_close;
/* /int24test[:HH]: INT 24h with the flags HH (hex, default 38h: Fail,
   Retry and Ignore allowed); prints, then exits */
void dosio_int24test(unsigned char ah);

#endif

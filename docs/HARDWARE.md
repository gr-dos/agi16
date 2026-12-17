# Target hardware

## Baseline

| | Requirement |
|---|---|
| CPU | 8088/8086 at 4.77 MHz, NEC V20/V30. C is compiled with `-0`, and every assembly module starts with `.8086`, so neither can emit 186+ instructions. |
| Memory | Goal: run in a 256 KB machine with DOS loaded. This matches the original 2.936 requirement. See MEMORY.md. |
| DOS | 2.0 or later (the libc16 baseline). GR-DOS and MS-DOS 3.3 are the main test systems. |
| Video | EGA or VGA (below). |
| Sound | the PC speaker. |
| Timer | PIT channel 0 as the BIOS sets it: mode 3, divisor 65,536 (18.2 Hz). agi16 puts it back to that on exit, not to whatever it found. A TSR that reprograms channel 0 is not supported in milestone 1 (the 8253 cannot report its mode, so the original setting cannot be read back reliably). |
| Media | The interpreter plus a small game should fit on a 360 KB floppy. |
| Not required | 286/386, protected mode, EMS/XMS, a mouse, sound cards. |

Interpreter 2.936 itself needed an 8088, 256 KB and DOS 2.x. It supported
CGA (RGB and composite), EGA, Tandy/PCjr, Hercules and MCGA/VGA, with PC
speaker or Tandy 3-voice sound.

## Graphics

AGI draws into two 160×168 logical screens: the visual screen (16
colours) and the priority screen (priority and control values). Each
logical pixel is doubled horizontally on a 320×200 display. The game area
starts at the top of the screen, as 2.936 places it when no
`configure.screen` has been called; a game that turns on the status line
or the input line moves it with `configure.screen`, which agi16 does not
implement yet.

agi16 keeps both logical screens in one packed buffer, which is the
source of truth (ARCHITECTURE.md, "Compositing"). A per-adapter
**blitter** copies changed rectangles to video memory. Adding an adapter
means adding a blitter, a text routine and a colour map; the interpreter
does not change. Like every module, a blitter is written in C first. It
is replaced by assembly only if measurement shows it is needed, and the
assembly version must produce the same framebuffer capture.

| Adapter | Mode | Video bytes for the game area | AGI colours | Status |
|---|---|---|---|---|
| EGA / VGA | 0Dh, 320×200×16, planar | 4 planes × 6,720 | exact | **milestone 1** |
| CGA | 04h, 320×200×4, interleaved banks | 13,440 | approximated: each AGI pixel is 2 CGA pixels, giving a 2-colour dither | stretch goal |
| Tandy / PCjr | 09h, 320×200×16 | 4 banks | exact | later |
| Hercules | 720×348 mono | — | dithered | later |

**Decision (2026-12-04): EGA first; CGA is a stretch goal.** Milestone 1
targets EGA mode 0Dh only. Exact colours let tests compare framebuffer
captures directly. The blitter interface is designed with CGA in mind,
so the interpreter core is never EGA-specific. Without an EGA or VGA
adapter, agi16 exits with status 1 and a message, having changed
nothing (`agi16 --info` shows what it detected). Until CGA is supported,
the CGA tests check exactly that rejection. For XT-class hardware tests,
this means an XT with an EGA card.

**EGA blitting.** One EGA byte per plane covers 8 screen pixels, which
is 4 AGI pixels. Dirty rectangles are therefore widened to multiples of
4 AGI pixels (ARCHITECTURE.md). For each row, the pairs of AGI pixels
are turned into table indices once; then for each plane, selected with
the Sequencer map mask in write mode 0, a byte is one OR of two lookups
in that plane's tables (2 KB in all), with no shifts.

**Placement.** The game area's 168 lines start at screen line 0 (text
rows 0-20), with lines 168-199 (text rows 21-24) below it, as 2.936
draws a game that has not called `configure.screen`
(OBSERVATIONS.md, "The screen"; #26).
In mode 0Dh's default palette, AGI colour n is EGA colour n, so the
colour map is the identity. Mode 0Dh is set with INT 10h function 00h,
and the mode agi16 found is put back the same way on exit
(`MC_VIDEO`), before the timer is restored. That is a BIOS call, which
is allowed inside INT 24h (above).

**Font:** text is drawn on a 40×25 grid of 8×8 cells, using the ROM 8×8
font. On EGA, INT 10h AX=1130h gives its address: `BH`=03h for
characters 00h-7Fh, 04h for 80h-FFh. This avoids shipping a
font, but has to be checked on real hardware. CGA, if it comes, uses
F000:FA6E plus the INT 1Fh vector.

## Sound (milestone 1)

PC speaker sound is **required in milestone 1**.

- **Format.** A sound resource starts with 4 little-endian offsets, one
  per voice. Each voice is a list of 5-byte notes: a 16-bit duration in
  **1/60 s ticks**, a 10-bit frequency divider, and an attenuation. `FF
  FF` ends the voice. The tone frequency is 111,860 / divider Hz
  (AGI Specs). NAGI uses 111,844, and agi16 is to be checked against
  2.936.
- **PC speaker.** Only the first voice is played, as on the original.
  PIT channel 2 runs in mode 3 with a divisor of divider × 1,193,182 /
  111,860, which is almost exactly divider × 32 / 3. Port 61h bits 0-1
  gate the speaker. A note at full attenuation (silence), or with a
  divider of 0, turns the speaker off for that note.
- **Commands.** These follow NAGI, and are to be confirmed against 2.936:
  - `load.sound(n)` loads the resource.
  - `sound(n, f)` first stops any sound that is playing, which sets that
    sound's flag. It then resets flag `f` and starts sound `n`. When the
    voice ends, flag `f` is set.
  - `stop.sound()` stops the playing sound, silences the speaker, and
    sets the stopped sound's flag.
  - `new.room` stops the sound in the same way.
  - If sound is disabled (flag 9 clear, per the AGI Specs), `sound(n, f)`
    sets `f` at once and plays nothing. agi16 sets flag 9 at start, as
    NAGI does. Clearing it while a sound plays stops the sound at the
    start of the next cycle, setting its flag (NAGI ends the voice at
    its next tick).
  - `quit` stops the sound first, setting its flag, even when the
    player then chooses to play on (NAGI).
  - A note of duration 0 is skipped (NAGI). The handler skips at most
    16 in one tick and goes on at the next, so a voice of thousands of
    them cannot hold the interrupt for long; the speaker is off while
    it does, since the note before has ended.
  - The PC speaker cannot change its volume: an attenuation below 15
    plays at full volume.
- **Concurrency.** Sound plays during gameplay. The interrupt handler
  steps through notes on its own, so the game keeps running while a
  sound plays. Ownership and synchronisation are below.
- **Completion timing.** The AGI flag is only ever set by the main loop,
  never by the interrupt handler. It is set at the start of the next
  interpreter cycle after the voice ends, so a logic never sees the flag
  change partway through a cycle. Exactly when 2.936 sets the flag,
  relative to the last note's end and to the cycle, is to be measured,
  and agi16 will match it.
- **Exit.** Every orderly exit path stops playback (below), which turns
  the speaker off (port 61h bits 0-1 cleared), before the timer and the
  heap are touched. `MC_SPEAKER`, set when a sound first starts, makes
  `machine_restore()` do it. Until then agi16 does not touch port 61h:
  `stop.sound`, `new.room`, `quit` and `sound` with `f9` clear leave a
  speaker another program left on as it was (step 240). Once agi16 has
  played a sound, stopping and the exit turn the speaker off, rather
  than restoring a tone found at start. PIT channel 2 is left with the last note's
  divisor: the BIOS sets it again for each beep, and `state` does not
  record it.

### Playback ownership and synchronisation

The interrupt handler reads note data from the sound resource
asynchronously. The rules below make sure the handler never reads freed
memory, and that a completion is never credited to the wrong sound.

- **Shared state.** One playback record is shared with the handler:
  - a far pointer to the current note, null when nothing is playing;
  - the ticks left in the current note;
  - the 16-bit **instance number** of the playback;
  - `done_instance`, the instance number of a playback that ended on its
    own, and is waiting for the main loop.

  The main loop also keeps the instance number it started, the AGI flag
  for that instance, and the resource number. The handler never touches
  those.
- **Critical sections.** The main loop changes the shared record only
  inside `snd_lock()` / `snd_unlock()`. `snd_lock()` saves FLAGS
  (`pushf`) and disables interrupts; `snd_unlock()` restores the saved
  FLAGS (`popf`) rather than executing `sti`, so the caller's interrupt
  state is kept. The handler runs with interrupts disabled (IRQ 0 is
  not re-entered), so it needs no lock.
- **Starting (publishing).** `snd_start(n, f)`:
  1. stops any current playback (below);
  2. increments the instance counter and resets flag `f`;
  3. in one critical section, sets the note pointer, the tick count and
     the instance number together. The handler therefore sees either no
     playback or a complete new one, never a mix.
- **Stopping (detaching).** `snd_stop()`, in one critical section:
  1. reads and clears the note pointer (detach);
  2. reads and clears `done_instance` (consume);
  3. turns the speaker off.

  After the critical section, if the detached playback, or the consumed
  completion, belongs to the main loop's current instance, its AGI flag
  is set once. Then the current instance is cleared. A completion for any
  other instance is discarded.
- **Ending on its own.** When the handler reaches `FF FF`, it turns the
  speaker off, sets `done_instance` to the playback's instance number,
  and clears the note pointer. At the start of each cycle the main loop
  consumes `done_instance` in a critical section. It sets the AGI flag
  only if `done_instance` equals its current instance. A completion left
  pending from a replaced sound can therefore never set the new sound's
  flag.
- **Freeing.** A sound resource is freed only after detaching. `res_free`
  of a sound resource calls `snd_stop()` first if that resource is
  playing. The handler moves only the pointer's offset: a resource lies
  in one segment, since libc16's far heap never lets a block cross one
  (its `docs/spec/heap.md`; `src/heap.h`), and `snd_start` checks it. `new.room` calls `snd_stop()` before it frees the room's
  resources. `machine_restore()` calls `snd_stop()` before it restores
  INT 8 and the PIT, and before anything is freed. The heap never moves
  a block, so the far pointer stays valid for as long as it is attached.
- **Tests** (the `sound` fixture family, steps 221-239, each also
  checking the state harness and the speaker bits; the dump's `SND `
  section gives the sound, its note and the speaker bits at each dump):
  - *replacement*: start sound A, then sound B before A ends. A's flag is
    set by the stop, B's flag only when B ends, and a completion left
    pending from A never sets B's flag (also with A and B sharing a
    flag). A game cannot leave a completion pending on purpose, since
    the main loop consumes it at the start of each cycle, so
    `/sndtest` does that with voices of its own: it waits until A has
    ended in the handler, then starts B;
  - *stop*: `stop.sound` during playback sets the flag once, and the
    speaker is off;
  - *room transition*: `new.room` during playback stops it, sets the
    flag, and frees the resource without a fault;
  - *exit during playback*: quitting, a data error and Ctrl-Break while
    a sound plays all leave the speaker off, the timer and vectors
    restored, and the exit status as expected.
- **Fixture.** Questive cannot generate sound yet, so milestone 1 has
  hand-written fixtures, the sound games of `scripts/make-fixtures`
  (built at test time, not committed). `ssnd` loads a short sound with
  known notes, starts it, records the cycle in which the completion flag
  is first seen (milestone 1 has no `increment`, so the cycle stands for
  a counter: the game keeps running while the sound plays), and quits
  then. They are original work and MIT licensed.
- Tandy 3-voice sound is later.

## Timer interrupt contract

agi16 reprograms PIT channel 0 and hooks INT 8 (IRQ 0). Both the
interpreter cycle (`v10`, in twentieths of a second) and the sound notes
(in sixtieths) are driven from it.

- **Rate.** Channel 0 is set to mode 2 with divisor **19,886**, which is
  60.001 Hz. Every third tick is a twentieth of a second.
- **BIOS chaining.** The handler adds the divisor it programmed (19,886)
  to a 16-bit accumulator of PIT counts. When the addition carries, 65,536
  counts (one BIOS tick) have passed, and it chains to the previous INT 8
  handler; the carry is the subtraction of 65,536. On average that is
  18.2 Hz, so the BIOS time of day and the diskette motor timeout stay
  correct. The tests check it: over a run, the BIOS tick count advances
  by agi16's ticks × 19,886 / 65,536, to within one.
- **EOI ownership.** Exactly one EOI is sent for each IRQ 0. When the
  handler chains, the previous handler sends it. When it does not chain,
  agi16's handler sends a non-specific EOI (`out 20h,20h`) before
  `iret`.
- **Registers.** The handler saves every register it uses, including
  `DS`, loads `DS` itself from a word in its code segment, and restores
  everything before `iret` or chaining. It saves FLAGS on entry too, and
  restores them before chaining, so the previous handler (perhaps a TSR)
  sees the live FLAGS it would have seen without agi16: IF and TF clear,
  and the interrupted code's condition flags. It runs on the interrupted
  program's stack and uses at most 32 bytes of it (6 now, for FLAGS,
  `AX` and `DS`, besides the interrupt's own 6). It is `src/int8.asm`;
  `src/timer.c` installs and restores it.
- **Atomic transitions.** Installing changes the INT 8 vector, the PIT
  rate and the two `machine_changed` bits in one section with interrupts
  off (FLAGS saved and restored, not `sti`). Removing does the same in
  reverse. So no IRQ 0 sees the new vector with the old rate, or the
  reverse, and the bits never lag the machine. The vector is read and
  written in the vector table itself, because INT 21h 35h and 25h need
  not keep interrupts off across two calls. An IRQ 0 that is pending
  when interrupts come back on is taken by whichever handler is then in
  place, and counted at that handler's rate. With the PIT count restarted
  by the reprogramming, the BIOS clock may lose or gain at most one tick
  (55 ms) at each transition.
- **Installing twice** does nothing: a second install would save
  agi16's own handler as the previous one and chain to itself forever.
  Both the bits and the vector itself are checked. Removing twice does
  nothing either.
- **No DOS or BIOS calls in the handler**, except chaining to the
  previous INT 8. The handler only updates counters, the sound state and
  PIT channel 2.
- **Shared counters.** The tick counter is 32 bits. The main loop reads
  it inside `snd_lock()` / `snd_unlock()` (saved and restored FLAGS), or
  reads it twice until both reads match. The sound playback record is
  only ever changed under that lock (above).
- **Installation and restoration.** Start-up installs, in this order,
  recording each step in a bitmask:
  1. the INT 23h (Ctrl-Break) handler and the INT 24h (critical error)
     handler;
  2. the INT 8 vector;
  3. the PIT channel 0 rate;
  4. the video mode.

  `machine_restore()` undoes only the recorded steps, in reverse order,
  and is idempotent. It makes no DOS call, so that the INT 24h handler
  can use it (below). The PIT goes back to mode 3 with a divisor of
  65,536, as the BIOS sets it. It is called on every orderly exit path,
  and is also registered with `atexit` by `machine_guard()`, which every
  module that changes the machine (the timer, the display) calls before
  its first change, so the safeguard is in place whichever comes first,
  including the display alone under `/gfxtest`. An exit path that
  forgets `machine_restore()` still cannot leave INT 8 pointing into
  freed memory, or the screen in mode 0Dh. If the registration fails,
  agi16 exits with status 3 before changing anything:
  - a normal quit;
  - a usage error after installation;
  - a data error, or out of memory;
  - Ctrl-Break: the INT 23h handler runs `machine_restore()`, then exits
    with status 4 rather than returning to DOS's default abort;
  - a failure partway through initialisation;
  - a critical error (below).
### Critical errors (INT 24h)

DOS calls INT 24h for a hardware or media error, such as a drive not
ready, a read fault or a bad sector. The handler's choices differ by
version. DOS 2.x allows Ignore, Retry and Abort, and **Ignore does not
make DOS report the failure**: the call can return success, with a full
count and invalid data in the buffer. DOS 3.0 adds Fail, and says in
`AH` which answers it allows for this error: bit 5 Ignore, bit 4 Retry,
bit 3 Fail; Abort is always allowed. Ralf Brown's Interrupt List (INT
24h) gives the substitutions for an answer that is not allowed: "if
IGNORE specified but not allowed, it is turned into FAIL", Retry
likewise, and "if FAIL specified but not allowed, it is turned into
ABORT". Abort "terminate[s] program as though INT 21/AH=4Ch called":
agi16's `atexit` handlers do not run. agi16 does not trust a DOS result
after a critical error, on any version.

- **The handler** makes no DOS calls at all. (Inside INT 24h, DOS 2.x
  allows only functions 01h-0Ch.) It is installed with libc16's
  `_harderr`, whose thunk calls it on a stack of its own with `DS` set
  to `DGROUP`. It stores the error code (`DI`), the `AH` flags and the
  drive in a `crit` record in `dosio.c`, setting `crit.pending`. Then it
  returns:
  - DOS 2.x: **Ignore** (AL=0). DOS returns to agi16 normally, its
    internal state is consistent, and the result is not trusted. (DOS 2.x
    sets no allowed-answer bits, and allows Ignore always.)
  - DOS 3.0 and later, Fail allowed: **Fail** (AL=3), so DOS also
    reports an error.
  - DOS 3.0 and later, Fail not allowed but Ignore allowed: **Ignore**,
    handled as under DOS 2.x.
  - DOS 3.0 and later, neither allowed: only Retry and Abort remain. The
    handler calls `machine_restore()`, which makes no DOS call (BIOS
    calls are allowed inside INT 24h), and returns **Abort**. DOS then
    ends agi16 with no message from agi16 and an exit status DOS
    chooses, but with the timer, and later the video mode and speaker,
    already put back. Returning Fail here instead would be turned into
    the same Abort, without the restore.

  It never returns **Retry**, because there is no user to fix the drive
  in M1, and a loop is possible.
- **One gateway for DOS I/O.** Every file operation agi16 makes (open,
  read, seek, close; and write, when save games come) goes through
  `dosio.c`. That module clears `crit_error.pending` before each DOS
  call. Afterwards, if `pending` is set, the call has failed, **whatever
  DOS returned**: the buffer is discarded, and the error is reported as
  a data error naming the file and the critical error code. `make check`
  fails if a C file other than `dosio.c` calls a libc16 file function.
  Assembly modules do no file I/O.
- **Terminating.** The data-error path runs after DOS has returned,
  outside INT 24h, so it may use DOS freely. It calls `machine_restore()`
  (timer, vectors, video, speaker), prints the message, and exits with
  status 2. A critical error is therefore always handled by an orderly
  exit, never inside the handler.
- **Rejected alternative.** Returning straight to agi16 from inside the
  handler, by unwinding DOS's stack frame, avoids Ignore. But on DOS 2.x
  it leaves DOS in an unstable state until a later function above 0Ch
  is called, and it needs version-specific stack layouts. Pointing the
  PSP's terminate address (offset 0Ah) at a clean-up routine, so that
  Abort could be used, runs clean-up from memory DOS has already freed.
  Both were rejected.
- **Tests.**
  - *Handler*: a test switch, `/int24test[:HH]`, installs the timer,
    then issues `int 24h` with prepared registers and the flags `HH`
    (default 38h: Fail, Retry and Ignore allowed), as DOS would. Under
    DOS 5.0 the handler must return 3 (Fail) for 38h, 0 (Ignore) for 20h,
    and 2 (Abort) with the timer already removed for 10h and 00h. Under
    `ver=2.11` it must return 0 for 38h and for 00h. In each, the record
    must be filled. The test also hooks INT 21h for the duration and
    counts calls, and the count must be 0.
    This only shows what the handler answers. Whether a real kernel
    passes those flags for a given error, and does what the Interrupt
    List says with the answer, is for the by-hand tests below.
  - *End to end, by fault injection*: a test switch, `/fault:read:N`,
    makes `dosio.c` behave as after an Ignore on the Nth read: it sets
    `pending`, reports full success, and fills the buffer with garbage.
    agi16 must exit with status 2, with the critical-error message, and
    the state harness must show the machine restored. This is run under
    `ver=2.11` and under 5.0, on the first read of a resource and on a
    later one.
  - *Real hardware and a real DOS 2.x* (by hand, recorded): run a game
    from drive A:, and open the drive door or remove the disk before a
    room change, on MS-DOS 2.x and on 3.3. agi16 must exit with status 2
    and leave the machine usable (for example, `dir` works and the clock
    keeps time). If the kernel allows neither Fail nor Ignore for that
    error, DOS aborts agi16 instead, and the machine must still be
    usable.

### Recoverable versus unrecoverable

- **Recoverable:** everything above, including critical errors. The
  machine is restored, and the exit status says why (ARCHITECTURE.md).
- **Unrecoverable:** a CPU hang, a stack overflow, or memory corruption
  by a bug. agi16 cannot restore the machine from those, and the timer
  stays reprogrammed until reboot. The input validation in
  ARCHITECTURE.md and the fixed buffer bounds exist to keep malformed
  game data in the recoverable class.

## Input

AGI's arrow keys toggle movement: pressing a key starts the movement, and
pressing it again stops it. Held-key state is not needed, so BIOS INT 16h
polling is enough. It works on every machine and leaves INT 9 alone.
`set.key` needs both the ASCII code and the scan code, which INT 16h
provides. Joystick and mouse support come later.

`src/kbd.asm` uses function 01h, which reports a waiting key with ZF
(libc16's `int86` does not return the flags), and function 00h, which
works on every keyboard; the enhanced keyboard's separate arrow keys
come through it with ASCII code E0h, which agi16 treats as 0. A
Ctrl-Break makes the BIOS put 0000h in the buffer, and agi16 stops when
it reads it, at the next poll: the main loop makes no DOS call, so
waiting for DOS's own INT 23h would not do. (DOS also notices the break
at its next call, and libc16's SIGINT handler gives the same exit.)
The tests type real keys with DOSBox-X's `AUTOTYPE`, and give the key
0000h from a key script to test the Ctrl-Break exit, which takes the
same path as the BIOS's 0000h. A Ctrl-Break from a real keyboard, through
the BIOS and DOS's INT 23h, is a hardware check still to do.

## Testing the advertised minimum

| Run | How | Checks |
|---|---|---|
| **8086 instructions** | DOSBox-X `cputype=8086`, which does not run 186+ instructions | every scenario test |
| **8086 instructions, statically** | `.8086` in every assembly module; `wcc -0`; optionally libc16's `scripts/check-8086` on the link map, which disassembles every object | build time |
| **256 KB** | DOSBox-X `dos mem limit=256`. `agi16 --info` reports the memory size, so a test confirms the limit was applied | every scenario test, with the peak heap reported |
| **XT speed** | DOSBox-X `cycles=300` (roughly a 4.77 MHz 8088) | scenario tests; a slow-down is recorded, not failed |
| **DOS 2.x version** | DOSBox-X `ver=2.11`. This only changes the reported version, under DOSBox-X's own DOS | `--info` reports 2.11; the INT 24h handler returns Ignore; the critical-error fault-injection tests |
| **A real DOS 2.x kernel** | MS-DOS 2.x booted from a disk image, by hand. Microsoft published MS-DOS 2.0 under MIT, which may allow an image in CI later; to be checked | each milestone, including the by-hand critical-error test |

`tests/run.sh` already runs the skeleton with `cputype=8086`,
`cycles=300`, `dos mem limit=256` and `ver=2.11`, and checks that
`--info` reports 256 KB and DOS 2.11.

## Physical test machines

| Class | Goal |
|---|---|
| DOSBox-X (CI) | the runs above, `machine=ega`, and `machine=cga` for the rejection test |
| XT-class 8088 4.77 MHz with EGA | milestone 1 sign-off "where feasible" |
| NEC V20 XT | measure the speed-up |
| 286 / VGA | sanity check |

Record each run: machine, CPU, adapter, DOS version, agi16 version, the
fixture used, and what was observed.

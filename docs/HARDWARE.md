# Target hardware

## Baseline

| | Requirement |
|---|---|
| CPU | 8088/8086 at 4.77 MHz, NEC V20/V30. C is compiled with `-0`, and every assembly module starts with `.8086`, so neither can emit 186+ instructions. |
| Memory | Goal: run in a 256 KB machine with DOS loaded. This matches the original 2.936 requirement. See MEMORY.md. |
| DOS | 2.0 or later (the libc16 baseline). GR-DOS and MS-DOS 3.3 are the main test systems. |
| Video | EGA or VGA (below). |
| Sound | the PC speaker. |
| Media | The interpreter plus a small game should fit on a 360 KB floppy. |
| Not required | 286/386, protected mode, EMS/XMS, a mouse, sound cards. |

Interpreter 2.936 itself needed an 8088, 256 KB and DOS 2.x. It supported
CGA (RGB and composite), EGA, Tandy/PCjr, Hercules and MCGA/VGA, with PC
speaker or Tandy 3-voice sound.

## Graphics

AGI draws into two 160×168 logical screens: the visual screen (16
colours) and the priority screen (priority and control values). Each
logical pixel is doubled horizontally on a 320×200 display. The game area
sits between the status line and the input line.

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
4 AGI pixels (ARCHITECTURE.md). A 256-entry word table (512 bytes)
converts a pair of AGI pixels into their 4 plane nibbles. Each plane is
written once, selected with the Sequencer map mask, using write mode 0.

**Font:** text is drawn on a 40×25 grid of 8×8 cells, using the ROM 8×8
font. On EGA, INT 10h AX=1130h gives its address. This avoids shipping a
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
- **Commands.** `load.sound(n)` loads the resource. `sound(n, f)` resets
  flag `f`, stops any sound already playing, and starts sound `n`. When
  the voice ends, flag `f` is set. `stop.sound()` silences the speaker
  immediately; whether it also sets the flag is to be checked against
  2.936. Flag 9 (sound enabled, per the AGI Specs) is honoured.
- **Concurrency.** Sound plays during gameplay. The interrupt handler
  steps through notes on its own, so the game keeps running while a
  sound plays.
- **Completion timing.** The handler sets a volatile "done" byte. The
  main loop turns it into the AGI flag at the start of the next
  interpreter cycle, so a logic never sees the flag change partway
  through a cycle. Exactly when 2.936 sets the flag, relative to the
  last note's end and to the cycle, is to be measured, and agi16 will
  match it.
- **Exit.** Every orderly exit path turns the speaker off (port 61h bits
  0-1 cleared) and restores PIT channel 2's gate.
- **Fixture.** Questive cannot generate sound yet, so milestone 1 has a
  hand-written fixture (`tests/fixtures/sound/`, built by a host script
  that will be added under `scripts/`). It is a logic that loads a short
  sound with known notes, starts it, moves a counter while it plays to
  show the game keeps running, and quits once the completion flag is
  set. It is original work and MIT licensed.
- Tandy 3-voice sound is later.

## Timer interrupt contract

agi16 reprograms PIT channel 0 and hooks INT 8 (IRQ 0). Both the
interpreter cycle (`v10`, in twentieths of a second) and the sound notes
(in sixtieths) are driven from it.

- **Rate.** Channel 0 is set to mode 2 with divisor **19,886**, which is
  60.001 Hz. Every third tick is a twentieth of a second.
- **BIOS chaining.** The handler adds the divisor it programmed (19,886)
  to a 32-bit accumulator. When that reaches 65,536 (one BIOS tick), it
  subtracts 65,536 and chains to the previous INT 8 handler. On average
  that is 18.2 Hz, so the BIOS time of day and the diskette motor
  timeout stay correct.
- **EOI ownership.** Exactly one EOI is sent for each IRQ 0. When the
  handler chains, the previous handler sends it. When it does not chain,
  agi16's handler sends a non-specific EOI (`out 20h,20h`) before
  `iret`.
- **Registers.** The handler saves every register it uses, including
  `DS`, loads `DS` itself from a word in its code segment, and restores
  everything before `iret` or chaining. It runs on the interrupted
  program's stack and uses at most 32 bytes of it.
- **No DOS or BIOS calls in the handler**, except chaining to the
  previous INT 8. The handler only updates counters, the sound state and
  PIT channel 2.
- **Shared counters.** The tick counter is 32 bits. The main loop reads
  it with interrupts disabled (`cli`, read both words, `sti`), or reads
  it twice until both reads match. Single bytes (the sound "done" flag)
  are `volatile` and need no lock.
- **Installation and restoration.** Start-up installs, in this order,
  recording each step in a bitmask:
  1. the INT 23h (Ctrl-Break) handler and the INT 24h (critical error)
     handler;
  2. the INT 8 vector;
  3. the PIT channel 0 rate;
  4. the video mode.

  `machine_restore()` undoes only the recorded steps, in reverse order,
  and is idempotent. It is called on every orderly exit path:
  - a normal quit;
  - a usage error after installation;
  - a data error, or out of memory;
  - Ctrl-Break: the INT 23h handler runs `machine_restore()`, then exits
    with status 4 rather than returning to DOS's default abort;
  - a failure partway through initialisation;
  - a critical error the game cannot continue from. The INT 24h handler
    returns Fail (AL=3) on DOS 3.0 and later. On DOS 2.x, where Fail
    does not exist, it returns Ignore, and agi16 treats the resulting
    short read as a data error.
- **Recoverable versus unrecoverable.**
  - Recoverable: everything above. The machine is restored, and the exit
    status says why (ARCHITECTURE.md).
  - Unrecoverable: a CPU hang, a stack overflow, or memory corruption by
    a bug. agi16 cannot restore the machine from those, and the timer
    stays reprogrammed until reboot. The input validation in
    ARCHITECTURE.md and the fixed buffer bounds exist to keep malformed
    game data in the recoverable class.

## Input

AGI's arrow keys toggle movement: pressing a key starts the movement, and
pressing it again stops it. Held-key state is not needed, so BIOS INT 16h
polling is enough. It works on every machine and leaves INT 9 alone.
`set.key` needs both the ASCII code and the scan code, which INT 16h
provides. Joystick and mouse support come later.

## Testing the advertised minimum

| Run | How | Checks |
|---|---|---|
| **8086 instructions** | DOSBox-X `cputype=8086`, which does not run 186+ instructions | every scenario test |
| **8086 instructions, statically** | `.8086` in every assembly module; `wcc -0`; optionally libc16's `scripts/check-8086` on the link map, which disassembles every object | build time |
| **256 KB** | DOSBox-X `dos mem limit=256`. `agi16 --info` reports the memory size, so a test confirms the limit was applied | every scenario test, with the peak heap reported |
| **XT speed** | DOSBox-X `cycles=300` (roughly a 4.77 MHz 8088) | scenario tests; a slow-down is recorded, not failed |
| **DOS 2.x version** | DOSBox-X `ver=2.11`. This only changes the reported version, under DOSBox-X's own DOS | `--info` reports 2.11; version-dependent paths (INT 24h Fail versus Ignore) |
| **A real DOS 2.x kernel** | MS-DOS 2.x booted from a disk image, by hand. Microsoft published MS-DOS 2.0 under MIT, which may allow an image in CI later; to be checked | each milestone |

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

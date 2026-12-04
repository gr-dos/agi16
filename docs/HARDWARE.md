# Target hardware

## Baseline

| | Requirement |
|---|---|
| CPU | 8088/8086 at 4.77 MHz, NEC V20/V30. Compiled with `-0`, so no 186+ instructions. |
| Memory | Goal: run in a 256 KB machine with DOS loaded. This matches the original 2.936 requirement. See MEMORY.md. |
| DOS | 2.0 or later (the libc16 baseline). GR-DOS and MS-DOS 3.3 are the main test systems. |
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

agi16 keeps both logical screens in memory as the source of truth. A
small per-adapter **blitter**, written in assembly, copies changed
rectangles to video memory. Adding an adapter then means adding a
blitter, a text routine and a colour map; the interpreter does not
change.

| Adapter | Mode | Video bytes for the game area | AGI colours | Notes |
|---|---|---|---|---|
| EGA / VGA | 0Dh, 320×200×16, planar | 4 planes × 6,720 | exact | Planar writes need either 4 passes with the map mask or a per-plane conversion table. Common on late XTs. Colours match the reference output exactly, which makes screen tests simple. |
| CGA | 04h, 320×200×4, interleaved banks | 13,440 | approximated: each AGI pixel is 2 CGA pixels, giving a 2-colour dither | Every PC/XT can have one. The original's exact dither table has to be found by observation. Composite artifact colour is a later option. |
| Tandy / PCjr | 09h, 320×200×16 | 4 banks | exact | Later. |
| Hercules | 720×348 mono | — | dithered | Later. Needs its own font and scaling. |

**Decision (2026-12-04): EGA first; CGA is a stretch goal.** Milestone 1
targets EGA mode 0Dh only. Exact colours let tests compare pixels directly
against ScummVM or Sierra 2.936 screenshots. CGA mode 04h is a stretch
goal, and the blitter interface is designed with it in mind, so the
interpreter core is never EGA-specific. Without an EGA or VGA adapter,
agi16 exits with an error (`agi16 --info` shows what it detected). For
XT-class hardware tests, this means an XT with an EGA card.

**Font:** text is drawn into the graphics screen on a 40×25 grid of 8×8
cells, using the ROM 8×8 font. On EGA, INT 10h AX=1130h gives its
address. On CGA, the first 128 characters are at F000:FA6E and the upper
128 come from the INT 1Fh vector. This avoids shipping a font, but has to
be checked on real hardware.

## Sound

AGI sound resources hold 3 tone voices and 1 noise voice, a format based
on the PCjr. On the PC speaker, the interpreter plays only the first
voice. agi16 does the same: PIT channel 2 drives the speaker, and note
timing comes from the timer interrupt.

Tandy 3-voice sound is a later option.

## Timing

- Variable 10 (`v10`) sets the delay between interpreter cycles, in
  twentieths of a second. Sierra games start at 2.
- Sound note durations use a finer tick. AGI Studio's sound format
  description has to be checked to confirm the unit.
- **Proposal:** reprogram PIT channel 0 to a multiple of 20 Hz (60 Hz,
  if that matches the sound unit) and hook INT 8. Count interpreter and
  sound ticks, and chain to the BIOS handler at an average of 18.2 Hz
  using a fractional accumulator, so the DOS clock stays correct. Restore
  the PIT and the vector on every exit path, including Ctrl-Break and
  critical errors.
- On an XT, a full-screen redraw may take longer than one cycle. The
  interpreter must slow down gracefully rather than break, and the
  blitter draws only changed rectangles.

## Input

AGI's arrow keys toggle movement: pressing a key starts the movement, and
pressing it again stops it. Held-key state is not needed, so BIOS INT 16h
polling is enough. It works on every machine and leaves INT 9 alone.
`set.key` needs both the ASCII code and the scan code, which INT 16h
provides. Joystick and mouse support come later.

## Physical test machines

| Class | Goal |
|---|---|
| DOSBox-X (CI) | `machine=ega` and `machine=cga`; `cycles` set to roughly XT speed for timing tests |
| XT-class 8088 4.77 MHz (CGA or EGA) | milestone 1 sign-off "where feasible" |
| NEC V20 XT | measure the speed-up |
| 286 / VGA | sanity check |

Record each run: machine, CPU, adapter, DOS version, agi16 version, the
fixture used, and what was observed.

# Architecture

## Modules

| Module | Responsibility |
|---|---|
| `main` | command line (`--help`, `--version`, `--info`, test switches), start-up, exit statuses, `machine_restore()` (HARDWARE.md, "Timer interrupt contract") |
| `res` | find the game files, read and validate the `*DIR` files, load resources from `VOL.x` (5-byte header `12 34`, volume, little-endian length), decrypt logic messages and `OBJECT` (XOR "Avis Durgan"), parse `WORDS.TOK`; validation at load time (below) |
| `dosio` | the only gateway for DOS file I/O; checks the critical-error record after every call and never trusts a DOS result after a critical error (HARDWARE.md, "Critical errors") |
| `heap` | `res_alloc` / `res_free` over libc16's far heap, with accounting and the `RES_MAX` limit (MEMORY.md) |
| `logic` | bytecode interpreter: action dispatch table, conditions (`if`, `not`, `or`, `else`), `call` / `return` with a bounded depth, `new.room` |
| `state` | variables, flags, strings, controllers, key map, special variables and flags (`v0` room, `v10` delay, `f5` new room, `f9` sound, ...) |
| `pic` | picture interpreter: vector drawing, flood fill (with a fixed span stack), pens, drawing into the packed buffer |
| `view` | view and cel decoding; mirrored cels are drawn by decoding each row into a 160-byte row buffer and drawing it reversed, so the resource is never modified |
| `obj` | animated objects: placement (nearest good position), motion, cycling, priority, control lines, horizon, collision, update lists, saved backgrounds (below) |
| `text` | message windows, `print` / `display`, the status line, the input line, `%` substitutions (Questive records the 2.936 quirks) |
| `input` | keyboard via INT 16h, `set.key` controllers, parser (`said`) |
| `gfx_ega` | set and restore the mode, blit a dirty rectangle, draw text, map colours. `gfx_cga` is a stretch goal |
| `snd` | PC speaker, the first voice only, stepped by the timer interrupt; playback publishing, detaching and instance-tagged completion (HARDWARE.md, "Playback ownership and synchronisation") |
| `timer` | INT 8 handler, PIT rate, tick counters, chaining to the BIOS (HARDWARE.md, "Timer interrupt contract") |
| `save` | save, restore and restart, in the directory `GRSAVE` chooses (below, "Save directory"; later milestone) |
| `debug` | test-only switches: key scripts, dumps, framebuffer capture (below) |

Every module, the blitters included, has a C reference implementation
first. Assembly replaces C only on a measured hot path, and must produce
identical logical dumps and framebuffer captures. That is checked by
running the same tests on a build with the C version (the same idea as
hello16's layout 3).

## Main loop (one interpreter cycle)

1. Clear the controllers and `v19` (the key pressed). Wait until `v10`
   twentieths of a second have passed since the last cycle, polling the
   keyboard while waiting (step 3), as NAGI does, so that a key is taken
   as soon as it comes.
2. Consume a pending sound completion, and set the AGI flag if it
   belongs to the current playback instance (HARDWARE.md).
3. Poll the keyboard once more (`src/input.c`). A key that `set.key`
   mapped sets its controller for the cycle; an arrow key sets `v6`,
   ego's direction, or 0 if ego already has that direction (press to
   start, press again to stop); any other key sets `v19`. Ctrl-Break
   stops agi16 (status 4). Feed the input line.
4. Update ego's direction from player input or program control.
5. Run logic 0 from the top. It calls room logics, and `new.room` ends
   the cycle early.
6. Move and animate objects. Check priority, control lines, the horizon
   and blocks.
7. Redraw changed objects (below) and blit the dirty rectangles.
8. Clear the per-cycle flags.

The exact order of the per-cycle side effects (which flags reset when,
and when the `v` registers such as ego's edge and direction are updated)
follows the AGI Specs. Each one is to be confirmed against 2.936 by a
fixture test.

## Compositing and buffer ownership

**The packed buffer.** One far buffer of 160×168 bytes holds every game
pixel. The low nibble is the visual colour and the high nibble is the
priority-screen value.

| Writer | Low nibble (visual) | High nibble (priority / control) |
|---|---|---|
| Picture drawing (`draw.pic`, `overlay.pic`) | yes | yes |
| `add.to.pic` | yes (the cel) | yes (the cel's priority, plus the optional control box) |
| Animated objects (cels) | yes | the object's priority where a pixel is drawn over a priority of 3 or more; a control value (0-2) under a drawn pixel stays (NAGI) |
| Text windows, menus, the status and input lines | never: drawn only to video memory | never |

*Changed with `obj`:* this table first said animated objects never
write the priority nibble. NAGI's objects do, so an object drawn later
with a lower priority is hidden by an earlier one where they overlap,
and agi16 follows NAGI (to be confirmed against 2.936 with two
overlapping objects). Control lines still survive: a drawn pixel keeps
a control value, and erasing puts every byte back. Movement checks run
with the updating objects erased, so they see the picture and the
stationary objects only.

**Saved backgrounds.** Before an object's cel is drawn, the bytes of its
rectangle in the packed buffer are copied into that object's save area
(width × height bytes, from the resource heap). Erasing writes them
back. Whole bytes are saved: since objects never change the high nibble,
restoring the whole byte restores the visual colour and leaves the
priority unchanged.

**Order and overlaps.**
- Objects are kept in two lists, as in AGI: *updating* objects and
  *stationary* ones (`stop.update`).
- Each list is drawn in ascending `y`, then by object number (NAGI; an
  object with a fixed priority sorts by its band's top row, when
  `set.priority` arrives), and erased in exactly the reverse order.
  Saved backgrounds therefore nest correctly however objects overlap.
- Each cycle erases and redraws the updating list. The stationary list
  is erased and redrawn only when one of its objects changes, or when an
  updating object's old or new rectangle intersects a stationary
  object's rectangle; in that case both lists are erased and redrawn in
  order.
- How 2.936 handles a stationary object and a moving one that overlap
  with conflicting priorities is to be confirmed with a fixture, and
  agi16 will match it.

**Room changes.** `new.room` forgets the objects without erasing them;
the lists keep the old room's saved backgrounds until their next erase
(usually the new room's `draw.pic`), which is their last use, and then
free them, so save areas sized for one room's large cels do not stay
for the rest of the game (test 166). Within a room each slot's save area
is reused, growing only for a larger cel.

**Tested overlaps** (`olayers`, tests 146 and 147): an object drawn over
another from below, both writing priority; separating them restores the
picture under the upper one, which a reversed erase order would not
(the lower object's next cel leaves that pixel transparent); a loop
change that changes the cel's size; repeated drawing over a signal line,
whose 2 survives. Two overlapping objects on the same row (the
object-number order) cannot be set up with the milestone's commands,
since placing or moving one onto the other's row is a contact; that
fixture waits for `ignore.objs` or `reposition.to`.

**Picture changes.** `draw.pic`, `overlay.pic` and `add.to.pic` first
erase every object (both lists, in reverse order), then change the
buffer, then redraw the objects. No saved background ever holds bytes
from an older picture.

**Pixel rule.** A cel pixel is drawn if it is not the cel's transparent
colour, and the object's priority is at least the effective priority of
that pixel. The effective priority is the high nibble, or, for a control
value (0-2), the first value below it in the same column that is not
0-2 (none: drawn). Water (3) counts as priority 3. This is NAGI's
reading, and the AGI Specs' "nearest band below"; to be confirmed.

**Mirrored cels.** A cel whose mirror bit is set is drawn flipped in
every loop except the one its bits 4-6 name. agi16 never changes the
loaded resource. With three or more loops sharing a mirrored cel, 2.936's
result may differ (to be observed: OBSERVATIONS.md).

**Dirty rectangles.** Each change records the union of an object's old
and new rectangles. Before blitting, rectangles are widened to multiples
of 4 AGI pixels in `x`, which is one EGA byte per plane (HARDWARE.md).
Overlapping rectangles are merged. When there are more than 8, the whole
game area is redrawn.

**The buffer and the screen.** The packed buffer is the logical state,
and what a dump records. The screen changes only where something is
blitted. `draw.pic` changes the buffer alone; `show.pic` blits the whole
game area. So after `draw.pic` without `show.pic`, a dump has the new
picture while the screen still shows the old one (tests 118 and 119),
and the end of a run blits only what is dirty, which `draw.pic` does not
make. Object changes are not marked for the screen either, from
`draw.pic` until `show.pic` (NAGI), and `draw.pic` forgets the marks
already made in the cycle, so a picture not yet shown never shows
through around an object: test 140 has ego walking on after an unshown
`draw.pic`, and the screen keeps the old picture with ego where it last
was; test 148 draws ego after `show.pic` and then an unshown picture in
the same cycle, and the screen keeps the old picture without ego. Text windows are drawn only to the screen (below).

**Text windows.** A window, message box or menu is drawn only to video
memory, over the game area, and its rectangle is recorded. While it is
open, game-area blits are clipped against it. Closing it blits the
packed buffer back over its rectangle. No save buffer is needed.
Opening one first blits the dirty rectangles, so the screen shows what
the buffer holds (a `show.pic` earlier in the cycle) before the window
covers it. The clipping rectangle is widened to whole EGA bytes, so up
to 3 pixels on each side of an open window are brought up to date only
when it closes (test 216 has ego walk through a window left open by
`f15`).

`print` (`src/text.c`) builds the text (`\` escapes, `%v`, `%m`, `%g`;
`%s`, `%o` and `%w` give nothing until strings, the inventory and the
parser exist), wraps it at 30 columns, centres the window in the 20
rows from the top of the game area (text row 0), and waits for Enter or Esc (or `v21`
half-seconds, or not at all with `f15`), all as NAGI does; the details,
and where agi16 differs from 2.936 (its printf-style second pass over
the text, which prints stack values for `%d` and the like), are in
`src/text.c`. `quit(0)` asks "Press ENTER to quit. Press ESC to keep
playing." the same way; `quit(1)` quits at once. Keys a window reads do
not reach `v19` or the controllers.

**Workspace** (MEMORY.md): the packed buffer (26,880 bytes), the blit
tables (2,048), the flood-fill span stack (4,096), the cel row buffer
(160), and the saved backgrounds, which come from the heap.

## Malformed input

agi16 runs game data in real mode, with nothing to stop a bad offset
corrupting memory. Every offset and length from a game file is therefore
checked before it is used, and whatever can be checked when a resource
loads is checked then.

| Data | Checks | When |
|---|---|---|
| `*DIR` files | length a multiple of 3, at most 256 entries; volume file exists | start-up |
| `VOL` entry | offset + 5 within the file; header `12 34`; volume byte matches; length ≤ `RES_MAX` (65,530) and within the file | load |
| Logic | bytecode length ≤ resource; **a full scan of the bytecode**: every command known (COVERAGE.md), operands within the bytecode, every `if` / `else` / `goto` destination inside the bytecode, `or` and `not` well nested, `said` word counts within bounds; message table within the resource; every message NUL-terminated within the resource | load |
| Logic, at run time | every argument by its letter in COVERAGE.md: a message (`m`) exists in the logic, an object (`o`) is below `OBJECT`'s animated object count, an inventory item (`i`) below its item count, a string (`s`) below 24, a controller (`c`) below 50; the logic, picture, view or sound a command loads exists; `call` depth ≤ 32 (2.936's real limit to be observed). A command agi16 does not implement yet is also an error (status 2, "... is not implemented yet") | when executed |
| Picture | ends with `FF` within the resource; every command `F0`-`FA` (a byte below `F0` where a command belongs, or `FB`-`FE`, is an error); `F0`, `F2` and `F9` have their argument byte, below `F0`; every other command's arguments are whole groups: a corner (`F4`, `F5`) or relative line (`F7`) has none or a whole first point, a line (`F6`) or fill (`F8`) whole points, a plot (`FA`) whole points, or whole texture-and-point triples after an `F9` with the splatter bit. NAGI stops quietly at a partial group; agi16 rejects the picture instead, so that `/check` reports it (2.936's handling is to be confirmed) | load |
| Picture, while drawing | coordinates are clamped to 159 × 167 as they are read, so nothing is written outside the buffer (NAGI's behaviour, to be confirmed against 2.936); the fill's fixed span stack (1,024 spans) running out is a data error | `draw.pic` |
| View | at least one loop, each with at least one cel; loop and cel offsets, and each cel's 3-byte header, within the resource; a loop past the header and loop table, and a cel past its own loop's cel table (loops sharing a cel table, and cels shared between tables, are allowed); cel width 1-160 and height 1-168; each RLE row stays within the cel width and ends with `00` within the resource; a mirrored cel's source loop exists | load |
| Objects, at run time | `set.view` of a view that is loaded; `draw` of an object with a view; `v6` (ego's direction) 0-8; an object being placed finds somewhere it can stand (2.936 would search for ever; agi16 stops once its spiral has passed every place inside the screen and below the horizon, sized from where the object started, which may be up to 255 in x and y: test 145 starts at (255,255) and finds the one place, at (0,100)). Positions outside the screen are clipped when drawn, never written outside the buffer | when executed |
| Sound | the four voice offsets within the resource; every voice ends with `FF FF` within the resource | load |
| `OBJECT` | the item table within the file; every name in the name area (not the item table) and NUL-terminated within the file | start-up |
| `WORDS.TOK` | every word decoded: within the file, at most 64 characters, starting with a letter, sharing no more characters than the word before; each letter's offset is the start of that letter's first word, the letters in order | start-up |

A failed check is a **data error**. agi16 calls `machine_restore()`,
which restores the video mode, the timer, the vectors and the speaker,
and then prints, for example:

    agi16: logic 3, offset 0x01A7: unknown action command 201

It then exits with status 2. It never continues with corrupt state.

**Exit statuses**

| Status | Meaning |
|---|---|
| 0 | the game quit normally |
| 1 | a usage error, or no EGA (nothing was changed) |
| 2 | a data error (above), including any file operation that hit a critical error (HARDWARE.md) |
| 3 | out of memory |
| 4 | stopped with Ctrl-Break |

Malformed data is tested with a **malformed-fixture suite**: a host
script derives corrupted copies of the good fixtures, for example a
truncated `VOL`, a bad header, an oversized length, an unknown command,
a branch out of range, an unterminated message, a bad cel offset, or an
over-long RLE row. Each must exit with status 2 and the expected
message, and the harness then confirms the machine state was restored
(below).

## Save directory (`GRSAVE`)

*Design only (issue #16). It is implemented with `save.game` and
`restore.game`, in a later milestone (COVERAGE.md, "Save files"). The
save format, slot names, game identity, temporary files and recovery
come from that work and are established independently
(LICENSE-PROVENANCE.md). This section decides where save files go, and
what that work must guarantee about them.*

`GRSAVE` is the convention shared by gr-dos programs (gr-dos/gr-dos#133).
It names one directory that holds a subdirectory of saved games for each
game. It works the same on GR-DOS, MS-DOS and PC-DOS, uses only DOS 2.0
calls, and needs no resident software.

### Choosing the directory

- **`GRSAVE` unset or empty** (after removing leading and trailing
  spaces): no change. Saving and restoring use the directory the save
  implementation chooses without `GRSAVE`, and nothing below applies.
- **`GRSAVE` set:** the save directory is `%GRSAVE%\NAME`, where `NAME`
  is the last component of the resolved game directory. For example,
  `GRSAVE=D:\SAVES` and the game in `C:\GAMES\GOLDRUSH` give
  `D:\SAVES\GOLDRUSH`. `NAME` comes from the game directory, never from
  where `agi16.exe` is.

**Resolving the game directory.** When `GRSAVE` is set, agi16 turns
`DIR` (or the current directory, when there is no `DIR`) into a full
path at start-up, once. The game directory does not change while the
game runs, since agi16 never changes directory.

1. The drive is the one `DIR` names, or else the current drive
   (INT 21h AH=19h).
2. If `DIR` has no `\` or `/` after its drive, it is relative. Start
   from *that drive's* current directory (AH=47h with that drive), which
   need not be the current drive's.
3. Normalize the result as below.

For example, `agi16 GOLDRUSH` run in `C:\GAMES`, `agi16` run in
`C:\GAMES\GOLDRUSH`, `agi16 ..\GOLDRUSH` run in `C:\GAMES\KQ3`, and
`agi16 C:GOLDRUSH` run on D: with `C:\GAMES` current on C: all give
`C:\GAMES\GOLDRUSH`, and so `NAME` = `GOLDRUSH`.

This does not use TRUENAME (AH=60h): that call needs DOS 3, and it would
follow `SUBST`, `JOIN` and network redirection to names the player
never typed. Resolving changes neither the current drive nor any
drive's current directory.

**Normalizing and validating a path.** The resolved game directory and
the value of `GRSAVE` are treated alike:
- `\` and `/` both separate, and are written as `\`.
- Repeated separators count as one, and a trailing separator is dropped,
  except in a root (`D:\`).
- `.` components are dropped. A `..` component removes the one before
  it. A `..` at the root is an error, not ignored, as DOS itself
  refuses it.
- The drive is one letter, `A` to `Z` in either case, written in upper
  case. Whether the drive exists is found out only when saving or
  restoring.
- Each component is a DOS 8.3 name, written in upper case:
  - one to eight characters, optionally a dot and one to three more;
  - letters, digits and ``! # $ % & ' ( ) - @ ^ _ ` { } ~`` only, so no
    wildcards (`*`, `?`), spaces, control characters or
    `" + , . / : ; < = > [ \ ] |` inside a name;
  - not a device name (`CON`, `PRN`, `AUX`, `NUL`, `COM1`-`COM4`,
    `LPT1`-`LPT3`, `CLOCK$`), with or without an extension;
  - not longer than 8.3. agi16 never truncates a name.

`GRSAVE` must also be a full path: a drive, a colon and `\` (`D:\SAVES`,
`D:\`). A relative path (`SAVES`, `D:SAVES`) and a UNC name
(`\\SERVER\SAVES`) are refused. `NAME` is checked as part of the
resolved game directory. A valid game directory therefore always gives
a valid 8.3 `NAME`, extension included (`KQ3.V2` gives
`D:\SAVES\KQ3.V2`).

**Length.** The save directory, normalized, `NAME` included, is at most
66 characters (`D:\SAVES\GOLDRUSH` is 17). A file's full path,
`DIR\NAME.EXT`, then fits DOS's 80 bytes with its NUL (66 + 1 + 12 + 1).
A path the player types in the save UI is checked the same way, against
80 bytes for the whole file path. The implementation must confirm the
limits of each DOS call it uses (AH=39h, 3Ch, 3Dh, 41h, 4Eh, 56h), not
take the buffer size alone as proof.

### Errors

Every problem that can be found without touching the disk is reported at
start-up. agi16 exits with status 1 before the game runs, rather than
letting the player find out at the first save:
- `GRSAVE` is not a valid full path (above);
- the resolved game directory is not valid (above), including a `..` at
  the root;
- the save directory is longer than 66 characters;
- the game is in the root of a drive (`C:\`, or `A:\` on a game's
  original floppy). Then there is no `NAME`, and agi16 does not make up a
  shared directory such as `%GRSAVE%\ROOT`. The message tells the player
  what to do:

      agi16: the game directory is a drive root (A:\); GRSAVE needs a
      named game directory. Clear GRSAVE (SET GRSAVE=) to play from the
      root, or move the game into a directory.

  agi16 does not try to tell whether the drive is a floppy.

Problems that only the disk can show (a missing drive, a full or
write-protected disk, a component that is a file, a failed write) are
reported when saving or restoring. The save UI shows the error. agi16
never quietly saves somewhere else, the game directory included.
Critical errors follow HARDWARE.md, "Critical errors".

### Saving and restoring

- **Creating directories:** saving creates whatever is missing, one
  component at a time from the root down (`D:\SAVES`, then
  `D:\SAVES\GOLDRUSH`), with AH=39h. To look for a component it uses
  find-first (AH=4Eh), which writes into the DTA. agi16 therefore:
  - sets a DTA of its own (AH=1Ah), after getting the previous one
    (AH=2Fh), and puts that back on every path, errors included;
  - checks that the entry found has the directory attribute (10h). The
    search attribute also matches ordinary files, so a component that
    exists as a file is an error.
  - makes these calls through `dosio`, like every other file call,
    checking for critical errors after each.

  Directories created before a later failure may stay. They are empty
  and harmless.
- **Restoring** creates nothing. A missing save directory means no saved
  games, the same as an empty one.
- **The save UI** offers the save directory as its default when
  `GRSAVE` is set. A bare file name the player types (no drive, no `\`
  or `/`) goes into the save directory. A name with a drive or a path is
  the player's override and is used as typed, relative to the current
  directory, not under `GRSAVE`. Restoring resolves names the same way,
  so a game saved under one setting can be restored under the same one.
- **What does not change:** the save format and the slot file names.
  Only the directory differs.

**What the save implementation must guarantee.** It chooses how; DOS
offers no atomic replace, and none is promised against a crash or a
power cut.
- *No incomplete save looks valid.* A save is written to a temporary
  file in the save directory first, and becomes the slot's file only
  once it is complete. A partial file is never offered by restore.
- *A failed save keeps the old one.* When writing a replacement fails
  in the ordinary way (disk full, a write error, a critical error
  failed), the slot's previous valid save is left as it was. The
  temporary file is deleted, best effort. The player sees the error.
- *A save belonging to another game is not replaced.* Two games whose
  directories share a `NAME` (`C:\GAMES\KQ3` and `D:\OLD\KQ3`) share a
  save directory. That is part of the convention, since moving the
  games root keeps the saves. But they may then use the same slot
  names. Before replacing a slot's file, the save checks the game
  identity recorded in it. If it is another game's, the save is refused
  with an error, and that file is kept as it was. Restoring checks the
  identity too.
- *Recovery after a crash* between the steps of a replacement (for
  example, a leftover temporary file) is designed with the save format.

`--info` will show the resolved save directory, or say that `GRSAVE` is
not set, so a setting can be checked without starting a game.

### Tests (with the save implementation)

Each case runs under DOSBox-X, on the minimum machine (DOS 2.11) as well:
- **`GRSAVE` unset, empty or only spaces:** the behaviour without it.
- **Existing and missing directories:** a save directory that exists,
  one missing, and one missing two levels down. All are created on save,
  none on restore.
- **Ways of naming the game directory:** relative, with `..`, with a
  drive and no path (`C:GOLDRUSH`), and not given (run from inside it).
  All give the same `NAME`.
- **Another drive's current directory:** D: current, `C:\GAMES` current
  on C:, operand `C:KQ3`, `GRSAVE=D:\SAVES`: the save directory is
  `D:\SAVES\KQ3`. Afterwards the current drive and both drives' current
  directories are unchanged.
- **Moving the games root:** saves are still found.
- **Two games:** two game directories give separate save directories,
  each with a save/restore round trip.
- **Same `NAME`, different games:** two games with different identities
  in directories with the same name, saving to the same slot name. The
  second save is refused, and the first game's file is unchanged.
- **Overrides:** a name with a drive or a path, used as typed. One whose
  full path is over 80 bytes is refused.
- **Normalizing (accepted):** `D:/SAVES`, `D:\SAVES\`, `D:\\SAVES`,
  `D:\SAVES\.\X\..`, and lower case. Each gives `D:\SAVES`.
- **Refused at start-up with status 1:**
  - a relative or UNC `GRSAVE`, a bad drive letter, and a wildcard,
    space or other invalid character;
  - a device name (`D:\NUL`, `D:\CON.TXT`), a component over 8.3, and a
    `..` at the root, in `GRSAVE` and in `DIR`;
  - a game in a drive root, with the message above;
  - length: a normalized save directory of exactly 66 characters is
    accepted, and 67 refused, with a trailing separator in `GRSAVE` not
    counted.
- **Failures when saving:** a component that is a file, a missing drive,
  and a write-protected disk. Each is reported, with no fallback.
- **Failed writes:** a disk that fills during a new save and during the
  replacement of an existing valid save. No partial file is offered by
  restore, the previous save restores as before, and no temporary file
  is left.
- **The DTA:** the machine-state harness shows the DTA unchanged after a
  save, a restore and a failed save.
- **The format:** the save format and slot names are the same with and
  without `GRSAVE`.

## Build and repository

The repository is `gr-dos/agi16`, set up from the hello16 template
(layout 1, C only), with JWasm assembly modules added in place of
hello16's NASM `.COM`:

    agi16/
      Makefile            large model, libc16 LIBC16L, JWasm for src/*.asm
      VERSION             0.00 until the first release (below)
      src/*.c, src/*.h, src/*.asm
      tests/run.sh        DOSBox-X suite (make test)
      tests/fixtures/     the pinned Questive baseline, hand-written fixtures
      tests/expect/       expected dumps and captures
      scripts/            fetch-libc16, fetch-jwasm, agi-opcodes, fixture tools
      patches/jwasm/      JWasm patches, copied from libc16
      docs/

**Versions:** these follow hello16's convention, with one addition.
`VERSION` is `0.00` until milestone 1 is done, and the release workflow
never releases `0.00`. Setting it to `0.01` in a PR releases the first
version.

Builds are reproducible: libc16, the Watcom snapshot and JWasm are
pinned, the version is compiled in, and there are no timestamps in the
output. `make check` verifies the fixture baseline, and `make test`
enforces the executable size gate (MEMORY.md) and runs the DOSBox-X
suite.

## Test design

A graphical real-mode program has to be tested by what it writes, so
agi16 has test-only switches that produce explicit, documented outputs.

### Switches

| Switch | Effect |
|---|---|
| `/keys:FILE` | read keystrokes from a script instead of the keyboard (below, "The key script"). Each line is a cycle number and an action: a key (ASCII and scan code, or a name), `dump`, or `capture`. The keyboard is still read for Ctrl-Break |
| `/cycles:N` | quit (status 0) after N cycles; N is from 1 to 4,294,967,295. The cycle count never wraps: without `/cycles` it stops at 4,294,967,295 |
| `/dump:FILE` | the logical dump file. Written at each `dump` line of the key script, and at the end of the run (`quit` or `/cycles`): a record each, one after another in the file |
| `/capture:FILE` | the framebuffer capture file. Written at each `capture` line that names no file of its own, and at the end of the run (`quit` or `/cycles`), after the last blit and before the mode is restored |
| `/fast` | ignore `v10` and run cycles back to back; the sound and timer still run |
| `/stats` | at the end of a run, after the machine is restored, print the cycles run, the timer ticks and the BIOS ticks that passed (counted from after the start-up: the timer, and the mode set; each end of the interval is one interrupts-off snapshot of both clocks), so the tests can check the 60 Hz rate and the BIOS chaining; then the most picture fill spans pending at once, and the heap in use at the end |
| `/nogfx` | run without setting a video mode (core-only tests). Without it, agi16 needs an EGA and runs the same loop in mode 0Dh. So far that is the logic interpreter, the timer and the display: logic 0 once per cycle, each cycle `v10` twentieths of a second after the last. Pictures and objects are drawn into the packed buffer either way (`/dump` shows them), and shown only with video. Sound plays either way. A text window is laid out but not drawn, and still waits for its key |
| `/trace` | print each logic command as it runs (below) |
| `/check` | load every resource in the directory files, with all the load-time checks, list each with its length, then the `OBJECT` and `WORDS.TOK` counts and the peak heap use, and exit. It sets no video mode, so it needs no EGA |
| `/errout` | write diagnostics to standard output instead of standard error, because the DOS test batches cannot redirect standard error |
| `/int24test[:HH]` | install the timer, call the INT 24h handler as DOS would with the flags `HH` (hex, default 38), and report what it returned and recorded and whether the timer is still installed (HARDWARE.md, "Critical errors") |
| `/timertest` | install the timer twice and remove it twice, reporting the vector and the recorded bits at each step (HARDWARE.md, "Timer interrupt contract") |
| `/sndtest` | play voices of its own and report the flags and the speaker at each step: `f9` clear, a replacement with a completion left pending, stopping, a shared flag, zero-length notes, and stopping a sound before its resource is freed (HARDWARE.md, "Playback ownership and synchronisation") |
| `/fault:read:N` | make the Nth DOS read behave as after an ignored critical error: reported success, garbage data, and the error record set |
| `/gfxtest:P` | needs an EGA: draw three test screens through the packed buffer, the dirty rectangles and the text routine, write their captures to `P1.CAP`-`P3.CAP` and the ROM font to `P.FNT` (P is at most 6 characters), restore the mode and exit. `scripts/check-captures` checks them (below) |
| `/fault:write:N` | make the Nth DOS write behave as after an ignored critical error: reported success, and the error record set |
| `/fault:full:N` | make the Nth DOS write write only half its bytes, as when the disk fills |
| `/fault:close:N` | make the Nth close of a file agi16 created fail with DOS error 6, counting every such file, however many are open at once (a dump file stays open while captures are written) |
| `/fault:spans:N` | give the picture fill a span stack of N entries (at most 1,024), so that the full-stack error can be tested |
| `/fault:atexit` | make registering the exit handler (`machine_guard()`) fail, which must exit with status 3 before the timer or the display changes anything |

### The logic trace

`/trace` prints a line for each action, condition and goto, before it
runs:

    CYCLE LOGIC:OFFSET COMMAND

The offset is hexadecimal, from the start of the logic's bytecode, as in
data-error messages. An argument is shown with its letter from
COVERAGE.md (`v10`, `f5`, `m1`, `o0`, `c1`), except plain numbers; a
message argument is followed by its text in quotes. A condition is
shown with its tests, `!` for not and `( || )` for an or, then
`-> true` or `-> false`. Tests are evaluated only as far as needed: a
false test outside an or makes the condition false, and a true test in
an or makes the or true (the AGI Specs, "Logic resources", the if
handler; to be confirmed against 2.936). The tests skipped are shown in
square brackets and are not run:

    2 1:0000 if (isset(f5)) -> true
    1 0:006A if ((isset(f5) || [has(i0)]) && equaln(v0,0)) -> true
    2 1:0006 print(m1) "Hello, World!"
    1 0:000D goto 0013

### The key script

`/keys:FILE` makes a run repeatable: the keys come from the script, by
cycle, instead of the keyboard. One action a line, `CYCLE ACTION`, the
cycles counted from 1 and in order; blank lines, and anything after a
`#`, are skipped:

| Line | Action |
|---|---|
| `N key A S` | in cycle N, the key with ASCII code A and scan code S, as INT 16h gives them (decimal, or hex with `0x`) |
| `N key NAME` | the same for `up`, `down`, `left`, `right`, `home`, `end`, `pgup`, `pgdn`, `stop` (the keypad's 5), `enter`, `esc`, or `break` (Ctrl-Break, `0 0`) |
| `N reply KEY` | a key (`A S` or a name) for a text window that waits in cycle N, or any key for `show.pri.screen`'s wait. The cycle's `dump` and `capture` lines that come before it in the script are done while the window is on the screen. If a window waits for Enter or Esc and the script has no reply left for its cycle, agi16 stops with a usage error rather than wait for ever, and so it does if `show.pri.screen` waits and the script has none; a window with `v21` set waits its time out instead. A reply that no window took by the end of its cycle (or the quit that ends the run) is a usage error too, so a window that should have waited cannot be skipped unnoticed: a window with `f15` set, which does not wait, takes no reply, and one with `v21` set takes the cycle's reply if the script has one, ending its wait at once |
| `N dump` | at the end of cycle N, after the screen is updated (or when `quit` ends it), a record in the `/dump` file |
| `N capture [FILE]` | at the same point, a capture to FILE, or to the `/capture` file (not with `/nogfx`) |

A cycle's keys are all taken at its start (step 3), before its dumps and
captures, whatever their order in the script; replies wait for a window. When `quit` ends a cycle
early, that cycle's `dump` and `capture` lines are still done, as the
cycle stands (no further step), before the end of the run's own capture
and dump record. Numbers are strict: decimal digits (leading zeros are
still decimal) or `0x` and hex digits, with no sign, within the field's
range; the switches' numbers are read the same way (`src/number.c`).
Lines end with LF or CR LF, the last perhaps with neither; a NUL byte, or
a CR anywhere else, is an error, since it would hide the rest of its
line. The script is read and checked before anything changes; a bad one
is a usage error (status 1) naming the file and line.

`scripts/check-dump` and `scripts/check-captures` name a record of a file
of several as `PATH@N` (the only record of cycle N), `PATH@N:K` (the Kth
record of cycle N, from 1: a `dump` line and the end of the run can share
a cycle), or `PATH@N+` (the last record, which must be of cycle N).

### Logical dumps

A logical dump is **explicitly serialized**: a documented, versioned
little-endian format, written field by field, with no raw structures and
no pointers. Each record has a header (`AGI16DMP`, format version, cycle
number) and these sections, each tagged and length-prefixed:

- the visual plane: 160×168 bytes, one colour per byte;
- the priority plane: 160×168 bytes;
- the variables (256 bytes) and flags (256 bits);
- each animated object, field by field: number, view, loop, cel, x, y,
  priority, direction, motion type, step, and the drawn, updating and
  stationary flags;
- the sound state: the resource number, note index, and done flag.

Format 1, as written now (`src/debug.c`): `AGI16DMP`, the format (16
bits) and the cycle (32 bits), then sections of a 4-character tag, a
32-bit length and the data: `VIS ` and `PRI ` (26,880 bytes each, a
value a byte, row by row), `VARS` (256 bytes) and `FLAG` (32 bytes, flag
n in bit n mod 8 of byte n / 8), then `OBJS`, 16 bytes for each animated
object from object 0: number, view, loop, cel, x and y (16 bits,
signed), priority, direction, motion (0, normal), step size, step time,
cycle time, flags (bit 0 animated, 1 drawn, 2 updating, 3 cycling), and
a zero byte. Then `SND `, 8 bytes: the sound playing (16 bits, FFFF
for none), the index of its note playing (16 bits, FFFF for none or
before the first note), port 61h's speaker bits (3 while sounding), a
zero byte, and the ticks from the cycle's start to the sample (16 bits,
at most FFFF). The sound plays on during a dump, so it is sampled
before the file is created or written; the note and the speaker depend
on time, not only on the cycle, and the age shows when they were read. A reader skips
sections it does not know. A dump file holds one record for each dump,
one after another: each `dump` line of the key script, then the end of
the run.
`scripts/picmap.py` reads dumps strictly: each section once, and the four
above all present with their lengths; `OBJS` and `SND `, which may be
absent, are checked when present: whole 16-byte records numbered from
0, 8 bytes, and their zero bytes (an object's byte 15, the sound's
byte 5) zero (`tests/host/dumps.sh`, run by
`make check`, gives it bad dumps). `scripts/check-dump` compares their
planes with the hand-authored maps in `tests/expect/pics/`, or checks
the cycle, variables and flags (`--state`, against the `state` fixture),
or named variables, flags and object fields (`--expect`, for the object
tests, whose expected planes are in `tests/expect/objs/`), or the cycles
of a file's records (`--records`).

**Fills.** Besides the hand-authored maps, the `FILL_CASES` pictures of
`scripts/make-fixtures` (rooms, a comb, islands, a winding corridor,
walls to the screen's edges, corridors that turn back, separate boxes)
are bounded by straight lines only, so `scripts/check-fill` can draw them
without any line algorithm and predict each fill with a breadth-first
search over single pixels, which shares nothing with agi16's span fill.
Disabling either of the span fill's two look-back branches fails the
turning corridors.

A host script (`scripts/dump-diff`) compares two dumps section by
section. Where they differ it reports coordinates or field names, not
offsets: the cycle; each plane's count of differing pixels, the
rectangle they lie in, and the runs of equal changes row by row
(`vis y 20, x 10-39: 0 -> 15`); variables and flags by number; object
fields by the names `scripts/check-dump` uses (`o0.x: 20 -> 21`, the
flags with their bit names); the sound fields; and any section it does
not know, by tag. `--ignore` leaves out sections or single fields
(`snd.age`, which depends on time, is the usual one). It exits 0 if the
dumps are the same, 1 if they differ and 2 on bad input. It also
renders the planes as PNG files for people to look at (`--png`), in
the EGA colours, with an image of each plane that dims the pixels the
two dumps share and a mask, white where they differ, so that a pixel
changed to black still shows (`tests/host/dumpdiff.sh`, run by
`make check`). Both records are validated whole before anything is
compared, ignored or drawn.

**Intermediate states:** scenario key scripts put `dump` lines at
several cycles, for example every 2 cycles while ego walks, so that the
path, the loop changes and the point where ego is blocked are all
checked, not just where it ends up.

### Framebuffer captures

A capture is read back from **EGA video memory** after a frame has been
blitted. agi16 selects each plane with the Graphics Controller's
read-map register and copies the 4 × 8,000 bytes of mode 0Dh, preceded
by a header. Captures test what dumps cannot: the blitter, the colour
mapping, byte-boundary alignment, the font and text rendering, message
windows, and the restoration of the area under a closed window.

The file is a 16-byte header, then planes 0 to 3, 8,000 bytes each, as
video memory holds them (40 bytes a line, bit 7 the leftmost pixel).
The header is `AGI16CAP`, then little-endian: the format (1, 16 bits),
the width (320, 16 bits), the height (200, 16 bits), the BIOS mode (0Dh,
8 bits) and the number of planes (4, 8 bits). Video memory, and the
ROM font `/gfxtest` saves, are copied through a 400-byte buffer in
conventional memory, not handed to DOS directly, because DOS may give a
whole-sector write's buffer to the disk controller's DMA, which cannot
be relied on to read the EGA's planes or an adapter ROM. The read plane
is selected again for each 400-byte piece.

A capture that cannot be written is a data error (status 2) with the
machine restored: the file cannot be created, a write meets a critical
error, the disk fills, or the close fails. The tests inject the last
three (`/fault:write:N`, `/fault:full:N`, `/fault:close:N`) at the end
of a run in mode 0Dh, and the first with a directory that does not
exist. The same `dosio_write` will serve save games.

**Checking the display without an oracle yet.** `/gfxtest:P` draws three
screens, and `scripts/check-captures` builds each from the same
description (the fill patterns, the text, the font agi16 used, read
from `P.FNT`, and the rectangles agi16 must have redrawn, worked out by
hand and written out in the script rather than computed by repeating the
widening and merging rule), expands the pixels into planes itself, and
compares. It shares no code with the blitter. Breaking the widening or
the merging in agi16 makes it fail. The screens cover:
pixels doubled, colour n as EGA colour n, the high nibble ignored;
rectangles widened to 4 AGI pixels, overlapping ones merged, one clipped
at the corner, a single pixel, a full-width line; 8 separate rectangles
redrawn alone and a ninth forcing a full redraw (`GFX_RECTS`); text on
two text rows below the game area (22 and 24), characters 80h-FFh from the second
ROM font, and clipping at column 40.

### Machine-state harness

`tests/dos/state.c` (with `stateio.asm`) is a small DOS program built
with the same toolchain, as `build/state.exe` by `make test`. It
records:

- the video mode;
- the INT 8, 9, 1Ch, 23h and 24h vectors;
- the PIT channel 0 reload value. The reload cannot be read, so the
  counter is latched over two BIOS ticks and the largest value kept,
  rounded up to a multiple of 1,024 because samples on a slow machine
  are hundreds of counts apart: 65,536 at the BIOS rate, 20,480 at
  agi16's 60 Hz. If the BIOS ticks stop, the measurement fails: the
  record says `pit reload: failed` and `state` exits with status 2;
- the speaker bits of port 61h;
- the free conventional memory: the largest free block, from INT 21h
  function 48h.

Every agi16 step in the test batch files runs through `run.bat`, which
runs `state` before and after agi16, including runs that end in a usage
error, a data error, Ctrl-Break or out of memory. The host requires
`state` to have exited with status 0 both times, both records to be
complete (exactly its nine lines, in order, each in its format, with a
measured PIT reload), and the two to be identical. The state before step 1 on each machine
must also be the BIOS's own (mode 3, 65,536, speaker off).

**The harness is tested too.** `state /break:video`, `/break:pit`,
`/break:speaker` and `/break:memory` each change one part of the state
(mode 0Dh; 60 Hz; the speaker on; a 16-paragraph block left allocated
under an owner that is no program), and the suite requires the record
taken after each to differ in that line and no other. `state /restore`
undoes them all, and the record after it must match the first.
`state /ticks:0` makes the PIT measurement fail, and the suite requires
two such records to be rejected although they are identical, as well as
identical records that are truncated, malformed, have an extra line or
a PIT reload of 0, or are missing.

### Oracles

Expected outputs come from sources independent of agi16's own code:

| Output | Oracle |
|---|---|
| Visual plane | screenshots of ScummVM, or of Sierra 2.936 under DOSBox-X, taken locally (Sierra files are never committed), decoded to 160×168 and reviewed once by a person |
| **Priority plane** | Ordinary screenshots cannot show it. Two oracles: (1) **hand-authored expected maps** for small hand-written pictures (lines, pens, fills against borders, control lines), each written from the AGI Specs; (2) for the fixture pictures, a hand-written logic that runs `show.pri.screen`, which makes 2.936 and ScummVM display the priority screen, captured locally as above (`qpri0`-`qpri2` in `scripts/make-fixtures`, one per entry of the manifest; each picture is identified by its payload's SHA-256 in `tests/expect/qpri/MANIFEST`, and its approved oracles are named by that hash, so a fixture refresh cannot attach an old oracle to a new picture). agi16 implements `show.pri.screen` as the AGI Specs describe it, so the same games run under it: the game area shows priority n as colour n until a key is pressed, then the picture again (with `/nogfx`, it does nothing); until 2.936 is observed, agi16's policy is: the status line and text rows are left as they are; a window left open (`f15`) stays on the screen over the priority screen, since every blit leaves it alone; the priority shown is the buffer's, the last picture drawn, and if that picture has not been shown, the screen it replaces is kept in EGA memory that is never displayed (page 1, which every EGA has) and put back when the key is pressed, so the picture stays unseen until `show.pic` (no heap is used) |
| Object state | positions, loops and blocking worked out from the fixture's geometry, for example "walking up, ego stops with `y` = 37, just below the horizon at row 36", and checked against 2.936 locally |
| Framebuffer | captures derived from an approved visual-plane dump by an independent host-side expansion (doubling pixels, EGA palette), plus a person's review of the first capture for each kind of screen |
| Machine state | the `state` records before the run |

Expected files go into `tests/expect/` once approved, with the oracle
used recorded beside them. Those for the `qpri` games go into
`tests/expect/qpri/` under their picture's hash
(`tests/expect/qpri/README.md`).

The oracle runs themselves are in ORACLES.md. `scripts/oracle-compare`
runs the scenarios under agi16 and under ScummVM, or 2.936 under
DOSBox-X, with keys at set times. Screenshots are grabbed from the
interpreter's window and decoded into captures (`scripts/shot-decode`),
then compared with agi16's captures and the hand-authored maps
(`scripts/cap-diff`).

### Kinds of test

1. **Resource and decoding tests**: loading, decryption, and parsing
   `WORDS.TOK` and `OBJECT`, on the fixtures and hand-written files.
2. **Picture tests**: the visual and priority planes against expected
   maps and dumps.
3. **Scenario tests**: the fixtures with key scripts, checking the
   intermediate and final dumps, the captures, the exit status and the
   machine state.
4. **Sound tests**: the sound fixture family. The game keeps running
   while the sound plays (the counter advances), and the flag is set at
   the expected cycle. The replacement, stop, room transition and
   exit-during-playback cases are in HARDWARE.md, "Playback ownership
   and synchronisation".
5. **Malformed-fixture suite** (above), and the **critical-error
   tests** (`/int24test`, `/fault:read:N`, under DOS versions 2.11 and
   5.0; HARDWARE.md).
6. **Minimum-machine runs**: the scenario tests again with
   `cputype=8086`, `cycles=300`, `dos mem limit=256` and `ver=2.11`
   (HARDWARE.md).
7. **CGA rejection**: on `machine=cga`, agi16 exits with status 1 and
   the state harness shows nothing changed. This lasts until CGA, the
   stretch goal, is supported.
8. **Hardware runs**: by hand, recorded as in HARDWARE.md.

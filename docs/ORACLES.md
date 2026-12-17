# Oracle comparisons

How agi16's screens are compared with those of independent interpreters,
run locally as black boxes (issue #21; MILESTONE-1.md, "Oracles"): the
tools, the scenarios, how to run them under ScummVM and under Sierra's
2.936, what can and cannot be observed this way, and the results so
far.

The rules are those of LICENSE-PROVENANCE.md:

- 2.936 and ScummVM are run as black boxes: only what they show on the
  screen for given keys is used. Nothing here reads, disassembles or
  instruments either program.
- No Sierra interpreter or game file is committed, cached or copied into
  a tool's output. The Sierra run uses a temporary directory, deleted
  afterwards, and its record names the interpreter's files by SHA-256
  only.
- agi16's own output is never the expected answer. The tools compare
  agi16 with the oracle. Where both agree, that is evidence for a person
  to review. It is not an approval.
- An observation is recorded only after it has been made, with the run
  that made it. Behaviour that these runs cannot show is listed under
  "Limits" as not observed. Nothing is filled in by guessing.

## Tools

All are host-side Python 3 scripts, with no imaging library. `make check`
runs their tests (`tests/host/oracle.sh`, and `tests/host/screens.sh`
for the approved screenshots).

| Script | Does |
|---|---|
| `scripts/shot-decode PNG OUT` | decodes a screenshot of the mode 0Dh screen into an agi16 capture file (ARCHITECTURE.md, "Framebuffer captures"). It accepts 320 × 200, or that scaled by whole numbers, and refuses a filtered or aspect-corrected image, a block of two colours, or a colour that is not within 8 levels of an EGA colour, naming the pixel |
| `scripts/cap-diff A B` | compares two screens, each a capture, a screenshot, a dump's plane (`vis:DUMP`, `pri:DUMP`) or a hand-authored map's (`mapvis:MAP`, `mappri:MAP`). It reports the differing pixels in runs, either over the whole screen or over the game area alone in AGI pixels (`--game`). The oracle's game area may start on another line (`--top-a`), or its whole screen may sit lower or higher (`--shift-a`, up or down); the lines moved off the screen must be black, or that is a difference. It exits 0 for the same, 1 for a difference, 2 for an input error, and 3 when a game area is not whole AGI pixels (text over it). `--png` writes the screens, a difference image and a mask |
| `scripts/oracle-shots` | runs a game under ScummVM, or under DOSBox-X with an interpreter directory and a DOS command, sends keys and takes screenshots at given times, and writes `RUN.txt`, the record of the run. A failed xdotool call (focusing the window, placing the pointer, sending a key) stops the run, and the error is recorded in `RUN.txt` |
| `scripts/oracle-record --run-by NAME --commit HASH OUTDIR...` | writes the provenance record of finished runs from their outputs, for `docs/oracle-runs/`: who ran them, the full commit, the Questive revision, the SHA-256 of the agi16.exe run, of every fixture file and of every interpreter file, each scenario's actions, and the reports. It writes no path and copies no file |
| `scripts/oracle-compare` | runs the scenarios below under agi16 (DOSBox-X, key scripts) and under an oracle (`scummvm`, `sierra DIR CMD`, or `agi16` to check the pipeline), compares every screenshot with its references, and writes `REPORT.txt`, giving each screenshot MATCH, DIFFER or ERROR. It exits 1 if anything is incomplete (an ERROR, or a run that failed), never for a DIFFER. With `approved` instead of an oracle, it compares agi16's own captures with the approved screenshots (below, "Approved"), needs no display, and exits 1 for a DIFFER too; `--require-approved` (as `make test` runs it) makes a screenshot with no approval an ERROR |
| `scripts/screens-manifest` | checks that `tests/expect/screens/MANIFEST` lists every scenario screenshot by its key, and that each approved screenshot there has a valid sidecar and belongs to a screenshot; `--write` rewrites it, `--key`, `--expect` and `--top` look one up, and `--approve` copies a run's capture in, only if the key from the run's own `RUN.txt` is the screenshot's key now |

`oracle-shots` and `oracle-compare`, but for `approved`, need an X display, `xdotool`,
ImageMagick's `import`, DOSBox-X, and ScummVM for the ScummVM runs. Run
them under Xvfb:

    xvfb-run -a -s '-screen 0 1024x768x24' scripts/oracle-compare ...

### How the screenshots are taken

A screenshot is a grab of the interpreter's window (`import -window`),
not a key sent to the interpreter. Neither the game nor the interpreter
can react to it, and no "screenshot saved" message appears on the
screen. ScummVM's Alt+S had both of these problems in early runs: one
of its messages appeared in a later screenshot, and some key presses
were lost. Grabs were checked against each interpreter's own
screenshots. On qpri1's priority screen, both decode to the same capture
pixel for pixel: ScummVM's Alt+S on 2026-12-11, and DOSBox-X's host
key + P with agi16 running, where both also equal agi16's own
`/capture`.

ScummVM draws its mouse pointer into the screen even with the mouse
disabled. `oracle-shots` moves the pointer to the window's bottom-right
pixel, where only its tip shows. The tip is black, on screen pixel
(319,199), which is black in every scenario.

### Checking the pipeline

`scripts/oracle-compare AGI16 OUTDIR agi16` runs agi16 itself as the
oracle: interactively under DOSBox-X, with keys at wall-clock times and
grabbed screenshots, exactly as the 2.936 run would be. This is no
evidence about AGI. It checks that the timing, the key delivery, the
grabs, the decoding and the references fit together, so every
screenshot must match. On 2026-12-11 every one did, in every scenario.

## Scenarios

`scripts/oracle-compare` defines them (`SCENARIOS`). Each one has:

- a game;
- a timed script for the oracle, giving keys and screenshots in
  milliseconds after the window appears;
- an agi16 key script that does the same by cycle, with captures;
- for each screenshot, its references.

Each screenshot is taken while the screen is still, well after the
moment it wants: a window waiting, ego blocked or standing, a picture
shown.

| Scenario | Game | Screenshots, and what they compare | Criterion (MILESTONE-1.md) |
|---|---|---|---|
| `hello` | hello | the greeting's message window over the empty game area | 4, `hello` |
| `room` | room | the room description over the picture. The logic quits (`quit(1)`) when the window closes, so there is no still screen of the picture alone | 4, `room` (visual) |
| `ego` | ego | the room description; ego standing at (80,140); then ego after walking up, left, down and right, each time until a control line or the screen edge blocks it | 4, `ego` |
| `quit` | ego | Alt+Z (Questive's `set.key` controller 1), then the `quit(0)` prompt | quit prompt |
| `world` | world | room 1's description; room 2's, after walking right off the edge; room 1's again, after walking left | 4, `world` |
| `plines` ... `pctrl` | hand-written | each picture against its hand-authored map's visual plane | 4, `pri` |
| `prlines` ... `prctrl` | hand-written | each picture's `show.pri.screen` against the map's priority plane | 4, `pri` |
| `qpri0` ... `qpri2` | Questive pictures | each picture's `show.pri.screen`, against agi16's priority plane. This is the oracle for the fixtures' priority planes (tests/expect/qpri/) | 4, `room`, `ego` (priority) |
| `tcontrol` | tcontrol | the `control` fixture's branches (`or`, `not`, `else`, `goto`, short-circuits), then a window showing the variable each set: `1 2 1 2 1 1 0 1 0 1` | 4, `control` |
| `tvis` | tvis | a window over a picture drawn but not shown (w2); a window replacing one left open with `f15` (w4); a window after `draw.pic` with no `show.pic` (w8) | task `text` |
| `tmsg` | tmsg | message windows: a hard break at 30 characters (m4), an escaped space that does not break (m5), "Message too verbose" (m6) | task `text` |

Each screenshot is compared with every reference, in two ways:

- the **game area** alone, in AGI pixels, with the oracle's game area
  starting at the line given by `--top` (0 to 32);
- the **whole screen** (against agi16's captures), with the oracle's
  screen moved up `--top` lines, so that its game area is where
  agi16's is. agi16 places the game area at line 0, as 2.936 does in
  these games (before #26 it used line 8; the results below from before
  then say so), and text windows are placed with the game area. The lines moved off the screen must be black:
  anything else there is a difference, so moving the screen cannot hide
  content.

A screen with text over the game area is not whole AGI pixels, so for
such a screen only the whole screen is compared. When `--top` is not 8,
the screens are also compared as drawn, with nothing moved, and that
result is reported for the record.

A reference matches when every comparison that applies matches; a
game-area match whose whole screen differs is not a match. Every
reference is tried, every variant included. Each screenshot is then:

- **MATCH**: a reference matches;
- **DIFFER**: none does. The closest is named (the fewest comparisons
  that differ, then the fewest pixels), with its difference images;
- **ERROR**: the comparison is incomplete: no screenshot, one that
  cannot be decoded, a reference that is missing or cannot be read, or
  a tool failure. Its diagnostics are in the report.

A DIFFER is an observation; an ERROR is not, and is never recorded as
one.

### Timing

The oracle's times are wall-clock times. Questive's logic 0 sets `v10`
to 2, so an interpreter that keeps time runs 10 cycles a second, and
each screenshot waits several seconds longer than the walk before it
needs. Two things cannot be pinned to a cycle this way, and the
references allow for both:

- **Ego's cel keeps cycling** while ego stands and while it is blocked
  (agi16's dumps show cel 0, 1, 2 in successive cycles, `dir` 0). A
  still screen therefore shows one of three cels, and three captures
  from successive cycles are given; a match with any one of them is a
  match. Position and loop are pinned exactly, but the cel only up to
  its phase.
- **Ego's cel on arriving in a room**, under the room's window, depends
  on the cycle in which the key was pressed. The `world` and `quit`
  scenarios therefore run agi16's key script three times, with the keys
  from cycle 3 onwards 0, 1 and 2 cycles later (`variants`).

## Running under ScummVM

    xvfb-run -a -s '-screen 0 1024x768x24' \
        scripts/oracle-compare --top 16 agi16.exe OUTDIR scummvm

ScummVM is started with a configuration of its own:

- the game is detected as an unknown fanmade AGI v2 game;
- the render mode is EGA;
- there is no scaling, filtering or aspect correction;
- sound is muted.

**ScummVM is not 2.936.** For an unknown fanmade game, ScummVM 2026.1.0
says "Emulating Sierra AGI v2.917" (recorded in each `RUN.txt` as
`emulates:`). It also uses its own fonts ("Using PC-BIOS font"). A
ScummVM result is a candidate, independent of agi16's code, but not an
observation of 2.936.

## Running under Sierra's 2.936

This needs a Sierra game whose interpreter is 2.936. The one available
for this project is Space Quest II 2.0D/F. The game is used only for its
interpreter files. Its own game files are left out of the run, so only
the fixture's resources can load.

1. Find the directory of the installed game, holding `SIERRA.COM`,
   `AGI`, `AGIDATA.OVL` and the other interpreter files. Nothing in it
   is changed; `oracle-shots` copies what it needs into a temporary
   directory, which it deletes afterwards.
2. Check how the release starts the interpreter. The command `CMD`
   below is what you would type in that directory, usually `SIERRA`. A
   release that starts through a batch file needs the command that the
   batch file runs.
3. Check the pipeline once on this machine (above):

       xvfb-run -a -s '-screen 0 1024x768x24' \
           scripts/oracle-compare agi16.exe OUTDIR-SELF agi16

4. Find where 2.936 places the game area. Run `qpri0`, whose priority
   screen is a single colour (4, red) over the whole game area, and
   list the lines that hold colour 4:

       xvfb-run -a -s '-screen 0 1024x768x24' \
           scripts/oracle-compare --only qpri0 agi16.exe OUTDIR-TOP \
           sierra /path/to/SQ2 SIERRA
       python3 -I -c 'import sys; sys.dont_write_bytecode = True
       sys.path.insert(0, "scripts"); import capfile
       p = capfile.read_cap("OUTDIR-TOP/qpri0/pri.cap")
       r = [y for y in range(200) if 4 in p[y]]; print(r[0], r[-1])'

   The first line printed is `--top`. Record it under "Results". If the
   game area is not 168 lines high, or any other screenshot fails to
   decode, stop and record what was seen.
5. Run every scenario:

       xvfb-run -a -s '-screen 0 1024x768x24' \
           scripts/oracle-compare --top TOP agi16.exe OUTDIR \
           sierra /path/to/SQ2 SIERRA

6. Review `OUTDIR/REPORT.txt`, each scenario's screenshots
   (`OUTDIR/SCENARIO/*.png`) and the difference images. If
   `oracle-compare` exited 1, or the report has any ERROR, the run is
   incomplete: fix what the report names and run again. Record the
   results below, keep the run's record in `docs/oracle-runs/`
   (`scripts/oracle-record --run-by NAME --commit HASH OUTDIR... >
   docs/oracle-runs/DATE-sierra-2.936.txt`), and open an issue for each
   difference that blocks milestone 1.

DOSBox-X runs with `machine=ega`, `cycles=max`, no aspect correction,
no scaler and no sound. 2.936 keeps time with the timer interrupt, so
the CPU speed does not change what a still screen shows.

## Limits

These are what screenshots can and cannot show. Anything listed here as
not observed is still to be observed by another means, or by hand.

- **Object state** comes from the screen alone. A position and loop are
  observed to the pixel when the cel is drawn where agi16 draws it;
  the cel is observed only up to its phase (above). Fields that do not
  show on the screen are not observed by these runs: the priority an
  object is given, its direction, its step size and times, and `v2`.
  Some are seen through their effect, for example where a control line
  stops ego.
- **The horizon** is not reached. The `ego` walks are stopped by
  control lines first: walking up stops at y 114, and walking left at
  x 77. Blocking at the horizon (row 36) is not observed. A scenario
  that set ego walking up (`v6` = 1, from the logic, in cycle 1) on an
  open picture did not move ego at all in 2.936, where agi16 walked it
  to the horizon (seen in a run whose record is incomplete, 2026-12-17);
  a scenario that walks ego with the Up key is still to be written.
- **Control flow** (`or`, `else`; the `control` fixture) is observed
  through `tcontrol`, which runs the fixture's branches and then shows
  the variable each one set in a window. Only those branches are
  observed.
- **Sound.** ScummVM runs muted, and a screenshot cannot show PC speaker
  timing or the completion flag, so neither is observed. Observing them
  would need an audio capture of 2.936 (DOSBox-X can record the speaker
  as a wave file) or a hand-written game that shows `f`-flag changes on
  the screen. The `sound` scenarios are not observed.
- **Text-window behaviour.** `tvis` and `tmsg` observe a window left
  open with `f15` and replaced, a window between `draw.pic` and
  `show.pic`, a hard break, an escaped space and "Message too verbose".
  Not covered: `v21`'s timed window, substitutions, the other too-verbose
  cases, the quit prompt with `f15` or `v21`, what a window leaves when
  it closes after `draw.pic`, and the OBSERVATIONS.md "To be observed"
  list. Some of these differ in 2.936 (Results, 2026-12-17).
- **`show.pri.screen`** is observed only while it waits for its key:
  the game area (its priority colours) and the rest of the screen.
- **The status line and input line** are off in every fixture, so they
  are not observed.
- **Mirrored cels.** The Questive `ego` view is mirrored, and the walks
  cover loops 0 to 3, so the mirrored loop is observed as drawn. A cel
  shared by three or more loops (OBSERVATIONS.md) is not.

## Results

### Approved

Approving an oracle needs a person's review. There are two approval
formats. The `qpri` priority screens are approved by picture
(tests/expect/qpri/README.md): the capture is stored under its
picture's hash as the oracle drew it, and its sidecar records the
review and `top`, the line the capture's game area starts on. The
scenarios' screenshots are approved by key (tests/expect/screens/README.md):
the SHA-256 of the game's files and the oracle's script up to the
screenshot, with the same sidecar; `make test` compares agi16 with
each (`scripts/oracle-compare agi16.exe OUTDIR approved`).

| Picture | Kind | Oracle | Reviewed | `top` |
|---|---|---|---|---|
| `qpri0` (room:0) | `pri.cap` | ScummVM 2026.1.0, emulating 2.917 | 2026-12-16 | 16 |
| `qpri1` (ego:0, world:0) | `pri.cap` | ScummVM 2026.1.0, emulating 2.917 | 2026-12-16 | 16 |
| `qpri2` (world:1) | `pri.cap` | ScummVM 2026.1.0, emulating 2.917 | 2026-12-16 | 16 |
| `qpri0` (room:0) | `sierra.pri.cap` | Sierra 2.936 (Space Quest II 2.0D/F) | 2026-12-16 | 0 |
| `qpri1` (ego:0, world:0) | `sierra.pri.cap` | Sierra 2.936 (Space Quest II 2.0D/F) | 2026-12-16 | 0 |
| `qpri2` (world:1) | `sierra.pri.cap` | Sierra 2.936 (Space Quest II 2.0D/F) | 2026-12-16 | 0 |

Each was checked against the priority drawing its picture's commands
call for, and matches agi16's capture of the same game. The 2.936 ones
come from the run with agi16 at line 0 (below; its record is
`docs/oracle-runs/2026-12-16-sierra-2.936-line0.txt`), and each one's
game area is the same, pixel for pixel, as ScummVM's for the same
picture. qpri0's picture draws no priority, so it shows only the
default fill and where the game area sits. No test reads these oracles
yet; one that does takes the oracle's game area from `scripts/qpri-manifest
--top NAME KIND`.

Every scenario screenshot has an approved 2.936 one (`sierra.cap`),
reviewed by Graham Ollis on 2026-12-17: 23 screens, as `ego window` and
`quit window` are one. They come from the same run with agi16 at line 0
(`top: 0`). Each was checked against what "Scenarios" says it shows;
the eight map screens (`plines` ... `prctrl`) are also the same, pixel
for pixel, as their hand-authored maps, and the three `qpri` ones are
the pictures approved above. `make test` compares agi16 with all of
them.

The screenshots of `tcontrol`, `tvis` and `tmsg` (#28; 7 screens) are
approved 2.936 ones too, reviewed by Graham Ollis on 2026-12-17, from
the run recorded in `docs/oracle-runs/2026-12-17-sierra-2.936-visible.txt`
(`top: 0`). The screenshots reviewed came from earlier runs of the same
scenarios, not recorded; the recorded run's captures are the same, byte
for byte.

### ScummVM, 2026-12-11

ScummVM 2026.1.0 (Feb 25 2026), SDL 2.32.10, emulating AGI v2.917,
under Xvfb. agi16 was built from this branch. The fixtures were at
Questive revision `ccbdf8e`, with the hand-written games from
`scripts/make-fixtures`. Command: `oracle-compare --top 16 agi16.exe
OUTDIR scummvm`.

| Scenario | Game area | Whole screen, moved up 8 lines |
|---|---|---|
| `hello`, `room`: windows | (text) | match |
| `ego`: window | (text) | match |
| `ego`: start, up, left, down, right | match | match |
| `quit`: window, prompt | (text) | match |
| `world`: room 1, room 2, back | (text) | match |
| `plines` ... `pctrl` (maps) | match | (maps cover the game area only) |
| `prlines` ... `prctrl` (maps) | match | (as above) |
| `qpri0` ... `qpri2` | match | match |

**One difference: where the screen sits.** ScummVM draws the game area
from line 16, and the whole screen, its windows included, is agi16's
moved down 8 lines. agi16 draws the game area from line 8. 2.936 draws
it from line 0 in these games (below), so neither matches it there.

Apart from that line, ScummVM's screens are the same as agi16's
everywhere these scenarios look:

- the Questive pictures, visual and priority;
- the hand-written pictures, against maps worked out by hand;
- ego's start, its four walks and where control lines stop it, with
  its loops;
- both room transitions and where ego arrives;
- the message windows' placement, size, border and text, word wrap
  included;
- the quit prompt.

### Sierra 2.936, 2026-12-16

The interpreter of Space Quest II 2.0D/F, the release this project uses
for 2.936, run under DOSBox-X 2026.01.02 (SDL2) with the command
`SIERRA`, under Xvfb. Its files, as `RUN.txt` records them (SHA-256;
the files themselves are not kept anywhere in this project):

    2d4c5389e6665570f83f024cdbe9b369d048b864183d2921ca45e7f6758021cc  AGI
    b145061a2385d65060d944ad3a2e39a421037d11970f0dcddff4049909c04bf9  AGIDATA.OVL
    15d34e22ec347684d687f52126d1fa841c9890e2dca0979a44280ea60d59d7d1  CGA_GRAF.OVL
    1fdf25c213c081023605147b16e41e5859ed9d929b87bebd89af62c61b8e650f  EGA_GRAF.OVL
    d670b9ad81492f6894481553a0b71d4ffb16c60dfb8868a47ae8ab5207fb06fa  HGC_FONT
    fac72c92f45341dd6859d64fea923169550a1d39b66f3b36a0cdfc93d8618288  HGC_GRAF.OVL
    3747b13b930b43a28eb9251ce06d01494ae8c52138018c0863e44b8b15814015  HGC_OBJS.OVL
    44f738f0896e1ef69ad2329d19a9378651277c72d32dd26e3e2a28bb4fcca7f5  IBM_OBJS.OVL
    3df3460f286212fc6d7c790bc848ea95917dab8361c330d2da315a239409e284  JR_GRAF.OVL
    04be812d4f645888a08f12b6994fa5984c7bae32cc16760ebc8e55ce9a9fb4b2  SIERRA.COM
    424b524c8f40cc03da64d74f4b6380f4c2302be8db649c28f913e24334717520  SIERRA.INF
    24994e1d7f5c335c56199d5042a28838bfdeee619e161625bd217c48d14acd45  SQ21589
    d11ac7bcfbef054f4875dc976d5b0c021394da080bebceabaad58492388ecf41  VG_GRAF.OVL

agi16 and the tools were at `main` `f275441`, the fixtures at Questive
revision `ccbdf8e`. The pipeline check (`agi16` as the oracle) gave 24
MATCH. The interpreter started without asking anything and chose EGA
itself.

**Where the game area starts (step 4).** qpri0's priority screen, a
single colour, was red on lines 0-167 and black on lines 168-199: 2.936
draws the 168-line game area from **line 0**. None of these games calls
`configure.screen`, so this is where 2.936 puts it when no game asks
otherwise. agi16 draws it from line 8 (and ScummVM from 16). This
settles #26: for these games, agi16's screen is 8 lines lower than
2.936's.

**Every scenario (step 5),** `oracle-compare --top 0 agi16.exe OUTDIR
sierra SQ2 SIERRA`: 24 MATCH, 0 DIFFER, 0 ERROR.

| Scenario | Game area | Whole screen, moved down 8 lines |
|---|---|---|
| `hello`, `room`: windows | (text) | match |
| `ego`: window | (text) | match |
| `ego`: start, up, left, down, right | match | match |
| `quit`: window, prompt | (text) | match |
| `world`: room 1, room 2, back | (text) | match |
| `plines` ... `pctrl` (maps) | match | (maps cover the game area only) |
| `prlines` ... `prctrl` (maps) | match | (as above) |
| `qpri0` ... `qpri2` | match | match |

Of the 24 screenshots, 16 were compared with agi16's captures, and
matched on the whole screen once moved down 8 lines (8 of them on the
game area too; the other 8 have text over it). The other 8 are the
hand-written pictures, compared with their hand-authored maps on the
game area alone, since a map covers nothing else; all 8 matched. So,
apart from where the screen sits, 2.936's screens are the same as
agi16's everywhere these scenarios look: the Questive pictures, visual
and priority; the hand-written pictures (game area only); ego's start,
its four walks and where control lines stop it, with its loops; both
room transitions and where ego arrives; the message windows' placement
relative to the game area, their size, border and text, word wrap
included; and the quit prompt. Compared as drawn, each of the 16
whole screens differs by the 8 lines.

The record of the runs, made by `scripts/oracle-record` from their
outputs, is `docs/oracle-runs/2026-12-16-sierra-2.936.txt`: who ran
them, the full commit, the Questive revision, the SHA-256 of the
agi16.exe run and of every fixture and interpreter file, each
scenario's actions, and both reports. It holds hashes only.

These are observations of a run, not approvals: no capture from it is
approved yet. What screenshots cannot show is under "Limits".

### Sierra 2.936 again, with agi16 at line 0 (#26), 2026-12-16

After agi16's game area moved to line 0 (`GFX_TOP`, commit `993451d`),
the same interpreter files (the same SHA-256 as above), DOSBox-X
2026.01.02, every scenario with the default `--top 0`: **24 MATCH, 0
DIFFER, 0 ERROR**. The 16 screenshots compared with agi16's captures
match on the whole screen as drawn, with nothing moved, and 8 of them
on the game area too (the other 8 have text over it); the 8 against
maps match on the game area. agi16 and 2.936 now draw these screens the
same, pixel for pixel, where the scenarios look. The record is
`docs/oracle-runs/2026-12-16-sierra-2.936-line0.txt`.

ScummVM 2026.1.0 at the same agi16, `--top 16`: every screen matched,
moved up 16 lines, in one full run. In a second, quit's prompt was a
DIFFER: ScummVM's screenshot at 6000 ms showed no prompt yet (its
timing, not agi16's), the kind of difference to look at in the
screenshot before believing.

### Sierra 2.936, scenarios that show control flow and windows (#28), 2026-12-17

The same interpreter files and DOSBox-X, agi16 at `d04a669` with #28's
scenarios, under `xvfb-run`, `--top 0`: `tcontrol`, `tvis` and `tmsg`,
**7 MATCH, 0 DIFFER, 0 ERROR**, each on the whole screen as drawn. The
record is `docs/oracle-runs/2026-12-17-sierra-2.936-visible.txt`.

Earlier runs of #28's first scenarios showed these differences. They
ran on the desktop's X display, not `xvfb-run`, and their record is
incomplete (one stopped at an `oracle-shots` crash on DOSBox-X's log,
since fixed), so they are not recorded: each is to be observed again,
with its own scenario, before agi16 changes.

- **A window closed after `draw.pic` with no `show.pic`** (`tvis`,
  cycle 8's window closed): 2.936 leaves the window's area white, the
  unshown picture 0; agi16 restores the blue screen that was shown.
- **The quit prompt with `f15` set** (`tquit2`, cycle 3): 2.936 had
  quit to DOS by the first screenshot, 3 s in; agi16 waits for the
  answer. Without `f15` (`quit`) 2.936 waits too.
- **`\%x` in a message** (`tmsg`, message 1): 2.936 shows `7373`, and
  the text runs past the window's right border; agi16 shows `%x`. The
  part past the border stays on the screen after the window closes.
- **`v6` set from the logic** (`horizon`): ego did not move in 2.936
  (above, Limits).
- **`tmsg` after cycle 6**: 2.936 showed "The disk is full. Press ENTER
  to continue." where message 7 (19 lines) was expected, and the
  screenshots after it fell out of step with the windows, so nothing
  from there on was compared.

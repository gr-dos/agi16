# Milestone 1

From #2: document the architecture, the license audit, resource and
command coverage, the memory strategy and the target hardware. Then show
a minimal Questive-generated AGI game loading and running under DOS: in
an emulator first, then on physical vintage hardware, including an
XT-class machine where feasible.

Scope decisions (2026-12-04): **EGA** only (CGA is a stretch goal), **PC
speaker sound required**, **JWasm**.

## Fixture baseline

The Questive fixtures are pinned in `tests/fixtures/` (see its
`README.md`): revision `ccbdf8e`, taken from that revision's CI
artifact, with checksums.

| Fixture | Questive chapter | Exercises |
|---|---|---|
| `hello` | 01-hello-world | resource loading, logic 0, `call.v`, a message window, `quit` |
| `room` | 02-a-room-of-your-own | picture drawing, `show.pic` |
| `ego` | 03-meet-ego | views, `animate.obj`, `position`, `draw`, arrow-key movement, priority, control lines, horizon, mirrored cels |
| `world` | 04-a-world-to-explore | a second room and transitions in both directions (`new.room`, `equaln`) |

Hand-written fixtures, which are original MIT-licensed work built by
scripts in `scripts/` (`make-fixtures` so far):

| Fixture | Exercises |
|---|---|
| `sound` family | PC speaker: `load.sound`, `sound`, `stop.sound`, the completion flag, gameplay continuing during sound; replacement, stop, room transition and exit during playback (HARDWARE.md) |
| `pri` | small pictures with hand-authored expected priority maps (`plines`, `pfill`, `ppens`, `pctrl`), the same with `show.pri.screen` (`prlines` ... `prctrl`), and the Questive pictures with `show.pri.screen` (`qpri0`-`qpri2`) for local oracle captures (ARCHITECTURE.md, "Oracles") |
| `control` | `or` (`FC`) and `else` (`FE`), which the Questive fixtures do not use |
| `words` | a dictionary with several letters and prefix compression (Questive's is empty) |
| `big` | a 65,530-byte logic, so that the peak heap use passes 64 KiB |
| malformed | corrupted copies of the above (ARCHITECTURE.md, "Malformed input"), by `scripts/make-malformed` |

`tests/fixtures/opcodes.tsv` is generated from the Questive fixtures
themselves by `scripts/agi-opcodes`, and `make check` keeps it current.
At this revision they use:

- 18 actions: `return`, `assignn`, `set`, `reset`, `new.room`, `call.v`,
  `load.pic`, `draw.pic`, `show.pic`, `discard.pic`, `load.view`,
  `animate.obj`, `draw`, `position`, `set.view`, `print`, `set.key`,
  `quit`
- 3 test commands: `equaln`, `isset`, `controller`
- the control codes `if` (`FF`) and `not` (`FD`)

Milestone 1 also adds the 3 sound actions, `or` and `else`. Supporting
this set is milestone 1. It is not compatibility with a newer Questive,
or with AGI 2.936 in general (COVERAGE.md).

The interpreter must also do, without any logic code:

- ego movement from the arrow keys (press to start, press again to stop)
- loop selection by direction (right, left, down, up)
- drawing in priority order, using the priority screen
- blocking at priority 0 control lines, and at the horizon (row 36 at
  room start)
- placing an object at the nearest acceptable position
- the message window, closed with Enter
- the "Press ENTER to quit. Press ESC to keep playing." prompt for
  `quit(0)`

Questive's `docs/agi-backend.md` records observed 2.936 details, for
example how `%` sequences display and where an object may start, and
agi16 must match the observed behaviour. Where that document describes
Sierra's source code (for example the mirroring routine), agi16 does not
use the description. It establishes the behaviour independently
(LICENSE-PROVENANCE.md, "Decision").

## Exit criteria

Every criterion is checked by `make check` and `make test` in CI, unless
it says otherwise. "Dump", "capture" and "state" are defined in
ARCHITECTURE.md, "Test design".

1. **Docs.** The documents in this directory are reviewed and merged.
   Decided: EGA first with CGA as a stretch goal, sound required, JWasm,
   and Sierra's recovered source is not read (LICENSE-PROVENANCE.md).
2. **Repository.** `gr-dos/agi16` exists, from the hello16 template, with
   protected `main` and CI. *Done.*
3. **Fixture baseline.** `make check` passes: the checksums match, and
   `opcodes.tsv` regenerates identically.
4. **Scenarios** (each also checks the exit status, and that the state
   is the same before and after):
   - `hello`: a capture shows the message window with its text. Enter
     ends the game with status 0.
   - `room`: the visual and priority planes in the dump match the
     approved expected planes, and a capture matches the expected
     framebuffer.
   - `ego`: a key script walks ego in all four directions, with dumps
     every 2 cycles. The positions, loops and cels match the expected
     sequence, including the cycle where ego is stopped by a control
     line and by the horizon. Captures at chosen cycles match.
   - `world`: ego walks into the second room and back. The room number,
     ego's arrival positions and the picture shown match at each step.
   - `sound`: the counter advances while the sound plays, the flag is
     set at the expected cycle, and port 61h shows the speaker off after
     exit. Replacing a sound, `stop.sound`, `new.room` and exiting
     during playback each set the right flag exactly once, never credit
     a stale completion to a new sound, and leave the speaker off.
   - `pri`: the priority planes match the hand-authored maps.
   - `control`: `or` and `else` take the expected branches.
5. **Robustness.** Every malformed fixture exits with status 2 and the
   expected message, and the state is the same before and after.
   Ctrl-Break during a game exits with status 4 and the state is
   restored. The critical-error tests pass under DOS versions 2.11 and
   5.0: the handler returns Ignore or Fail, makes no DOS calls, and an
   injected ignored error ends in status 2 with the machine restored.
   The by-hand critical-error test is recorded under criterion 8. On `machine=cga`, agi16 exits with status 1 and nothing is
   changed.
6. **Minimum machine.** The scenarios pass with `cputype=8086`,
   `dos mem limit=256` and `ver=2.11`. With `cycles=300` they finish;
   speed is reported, not gated.
7. **Size and memory.** CI fails if `agi16.exe` is larger than 65,536
   bytes (MEMORY.md). The peak heap use for each fixture, and the free
   conventional memory needed, are **reported** in the test output and
   recorded here; they are not gated.
8. **Hardware** (by hand). The Questive fixtures and the sound fixture
   run on an XT-class machine with EGA (or the closest available), and
   the run is recorded as in HARDWARE.md. A speed shortfall is recorded,
   not treated as a failure.

## Tasks

- [x] Record the decision on Sierra's recovered source: not read.
- [ ] Review and merge these documents.
- [x] Create `gr-dos/agi16` from hello16. Switch to the large model and
      LIBC16L, and add JWasm.
- [x] `--info` (memory, DOS version, video mode, EGA), the
      minimum-machine DOSBox-X run, and the executable size gate.
- [x] Pin the Questive fixtures; `scripts/agi-opcodes`, `opcodes.tsv`,
      `make check`.
- [x] Check every COVERAGE.md signature against the AGI Specs command
      reference.
- [x] `tests/dos/state.exe`, and before-and-after state checks in
      `tests/run.sh`.
- [x] `debug`: `/keys`, `/cycles`, `/dump`, `/capture`, `/fast`,
      `/nogfx`; the dump format document; `scripts/dump-diff`.
      *`/dump` writes format 1's plane, variable, flag, object and
      sound sections, a record at each key script `dump` line and at
      the end; the format is in ARCHITECTURE.md, "Logical dumps".
      `scripts/dump-diff` compares two records by name and draws their
      planes as PNG files (`tests/host/dumpdiff.sh`).*
- [ ] `main`: exit statuses, and `machine_restore()` with the
      installation bitmask and INT 23h. *The statuses, the bitmask and
      the Ctrl-Break handler are in; each module adds its restore step
      (the timer's is in). `input` notices Ctrl-Break at each poll;
      the exit is tested with a scripted Ctrl-Break (the key 0000h),
      with video. A Ctrl-Break from a real keyboard (BIOS, INT 23h) is
      a hardware check still to do.*
- [x] `dosio` and the INT 24h handler (never Abort or Retry); the CI
      check that file I/O goes only through `dosio`; `/int24test` and
      `/fault:read:N`.
- [x] `res` and `heap`: DIR and VOL readers with every check in
      ARCHITECTURE.md, decryption, `OBJECT`, `WORDS.TOK`, `RES_MAX`,
      accounting. The checks of views and sounds, and the bytecode
      scan, come with their modules. `/check`, and the first malformed
      fixtures (`scripts/make-malformed`).
- [x] `logic`: the load-time bytecode scan; the dispatcher; the M1
      commands, tests and control codes; the call depth limit. *The
      sound commands came last, with `snd`. `/nogfx`, `/cycles` and
      `/trace` run it.*
- [x] `timer`: the INT 8 handler (60 Hz, BIOS chaining, EOI ownership),
      and the main loop with `v10`. The main loop's other steps (sound,
      input, motion, redrawing) come with their modules.
- [x] `pic`: all drawing commands and pens, and the flood fill with its
      fixed span stack. *Checked against hand-authored maps
      (`tests/expect/pics/`); the Questive pictures still need their
      locally captured oracle. Erasing and redrawing objects around
      `draw.pic` comes with `obj`.*
- [x] `gfx_ega`: mode 0Dh, the blit table, dirty rectangles, ROM font
      text, captures. *The game area's position: 2.936 draws it from
      line 0 in the fixtures, which do not call `configure.screen`;
      agi16 draws it from line 8, to be changed (#26; OBSERVATIONS.md,
      "The screen"). ScummVM, emulating 2.917, draws it from line 16.*
- [x] `text`: message windows, restored from the packed buffer; the quit
      prompt. *`print` and `quit(0)`, with `%` substitutions, wrapping,
      "too verbose", `f15`, `v21`, and blits clipped around an open
      window; checked against captures built from the text alone
      (`check-captures --window`), with key scripts' `reply` lines. The
      `hello` scenario is step 211. The status and input lines,
      `display` and the other window commands come later.*
- [x] `view` and `obj`: cel drawing, mirroring, placement, motion,
      priority, control lines, the horizon, and the compositing rules
      (ARCHITECTURE.md). *Normal motion and cycling, which is all the
      milestone's commands reach; ego moves by `v6`, which the arrow
      keys set. Checked against hand-authored state and maps
      (`tests/expect/objs/`).*
- [x] `input`: INT 16h and `set.key`. *The arrow keys, `set.key`
      controllers, `v19` and Ctrl-Break, with `/keys`; the Questive
      `ego` walk is driven by a key script (step 180), and real keys by
      DOSBox-X's `AUTOTYPE` (step 185). The input line comes with
      `text`.*
- [x] `snd`: PC speaker playback; `snd_lock` with saved FLAGS;
      publishing, detaching and instance-tagged completion; stopping
      before freeing; the replacement, stop, room transition and exit
      tests. *Steps 221-239: the sound games in `scripts/make-fixtures`
      (the `sound` fixture family) and `/sndtest`, whose own voices
      cover a completion left pending at a replacement, which a game
      cannot make happen on purpose.*
- [x] Hand-written fixtures and their scripts: `sound` (done, with
      `snd`), `pri`, `control`, malformed. *`control`, `words`, `big`
      and most malformed cases came with the modules they test. `pri`
      adds `PIC_CONTROL` (control lines bounding the priority fills,
      `tests/expect/pics/pctrl.map`) and `show.pri.screen`: the `pr`
      games show each hand-written picture's priority screen, checked
      against its map (steps 245-253, 257), and `qpri0`-`qpri2` the
      Questive pictures', for local 2.936 captures (step 1000+N for
      `qpriN`, one per entry of `tests/expect/qpri/MANIFEST`). `prhide` shows it over a
      picture drawn but not shown (step 263), and `prkeys` checks that
      its key reaches no controller, v19 or ego (steps 264-269). The last malformed cases
      (steps 258-262) load a picture, view or sound the game lacks, or
      whose entry is `FF FF FF`, and map controller 50.*
- [ ] Oracles: approved expected planes and captures, with the oracle
      recorded (for the `qpri` games, named by picture hash in
      `tests/expect/qpri/`, issue #15); local 2.936 and ScummVM comparisons, including note
      timing and the sound flag. *Issue #21. The tools and scenarios are
      in ORACLES.md: `scripts/oracle-compare` runs agi16 and an oracle
      (ScummVM, or 2.936 under DOSBox-X), and compares every still screen
      by game area and by whole screen. ScummVM (emulating 2.917) matched
      every scenario except one thing: it draws the screen 8 lines lower
      than agi16 (ORACLES.md, "Results"). Approved: the priority screens
      of qpri0-qpri2, from ScummVM, stored as drawn with `top: 16` in
      their sidecars (PR #31). 2.936 (Space Quest II 2.0D/F, 2026-12-16)
      matched every scenario, with its game area from line 0 where
      agi16's is at line 8 (#26). Still to do: agi16's game area at line
      0 (#26); approval of 2.936 captures and the other expected
      outputs by a person; and what screenshots cannot show (ORACLES.md,
      "Limits"): note timing and the sound flag, `or`/`else`, the
      horizon, and object fields that are not drawn.*
- [ ] Measure and record size and memory. Run on hardware and record the
      results.
- [ ] Set `VERSION` to 0.01, which releases it.

# Milestone 1

From gr-dos/gr-dos#122: document the architecture, the license audit,
resource and command coverage, the memory strategy and the target
hardware. Then show a minimal Questive-generated AGI game loading and
running under DOS: in an emulator first, then on physical vintage
hardware, including an XT-class machine where feasible.

## Fixtures

What Questive can build today (December 2026):

| Fixture | Source | Exercises |
|---|---|---|
| `hello` | `tests/golden/hello` in Questive | resource loading, logic 0, `call.v`, a message window, `quit` |
| `room` | tutorial chapter 2 (`island.qv`, `beach.agp`) | picture drawing, `show.pic` |
| `ego` | tutorial chapter 3 (`ego.agv`) | views, `animate.obj`, `position`, `draw`, arrow-key movement, priority, control lines, horizon, mirrored cels |

The fixtures are regenerated with a pinned Questive revision. Commit the
generated files together with that revision and Questive's license. Check
the provenance of the tutorial art first (LICENSE-PROVENANCE.md).

The bytecode Questive emits uses 18 actions (`return`, `assignn`, `set`,
`reset`, `new.room`, `call.v`, `load.pic`, `draw.pic`, `show.pic`,
`discard.pic`, `load.view`, `animate.obj`, `draw`, `position`,
`set.view`, `set.key`, `print`, `quit`) and 3 conditions (`isset`,
`controller`, `not`).

The interpreter must also do, without any logic code:

- ego movement from the arrow keys (press to start, press again to stop)
- loop selection by direction (right, left, down, up)
- drawing in priority order from the priority screen
- blocking at priority 0 control lines and at the horizon (row 36 at room
  start)
- placing an object at the nearest acceptable position
- the message window, closed with Enter
- the "Press ENTER to quit. Press ESC to keep playing." prompt for
  `quit(0)`

Questive's `docs/agi-backend.md` records the 2.936 details for each of
these: `%` handling, mirroring and the start position. agi16 must match
that behaviour.

## Exit criteria

1. The docs in this directory are reviewed and merged. Decided on
   2026-12-04: EGA first with CGA as a stretch goal (HARDWARE.md), and
   JWasm (MEMORY.md). Still open: the policy on reading Sierra's
   recovered source (LICENSE-PROVENANCE.md).
2. `gr-dos/agi16` exists, built from the hello16 template, with
   protected `main` and CI. Done: the skeleton builds `agi16.exe` in the
   large model with a JWasm module, and tests it under DOSBox-X on an EGA
   machine and a CGA machine.
3. `make test` under DOSBox-X passes for:
   - `hello`: the message is shown, Enter quits, the exit status is 0,
     and the video mode and the timer are restored
   - `room`: the visual and priority dumps match the expected dumps
   - `ego`: a key script walks ego in four directions, and the dumped
     positions, loops and blocked moves match the expected values
4. The same three fixtures run on an XT-class machine (or the closest
   machine available) and the run is recorded. A speed shortfall is
   recorded, not treated as a failure.
5. Reported, but not yet a gate: `agi16.exe` size, peak heap use per
   fixture, and the free conventional memory needed.

## Tasks

- [ ] Review and merge these docs; record the decision on Sierra's
      recovered source.
- [x] Create `gr-dos/agi16` from hello16. Switch to the large model and
      LIBC16L, and add JWasm.
- [ ] `res`: the DIR and VOL readers, decryption, `OBJECT`,
      `WORDS.TOK`. Tests on hand-made fixtures.
- [ ] `heap`: accounting, and out-of-memory reporting.
- [ ] `debug`: `/keys`, `/cycles`, `/dump`, `/fast`, `/nogfx`.
- [ ] `logic`: the dispatcher, the M1 commands and conditions, and
      `if` / `not` / `or` / `else`. Unknown commands stop with a clear
      error naming the logic and the offset.
- [ ] `timer` and the main loop, with `v10`.
- [ ] `pic`: all drawing commands and pens, and flood fill. Compare
      against independently captured expected dumps.
- [ ] `gfx_ega`: mode 0Dh, blitting dirty rectangles, ROM font text, and
      restoring the mode.
- [ ] `text`: the message window, and the quit prompt.
- [ ] `view` and `obj`: cel drawing, mirroring, placement, motion,
      priority, control lines and the horizon.
- [ ] `input`: INT 16h and `set.key`.
- [ ] Measure and record size and memory. Run on hardware and record the
      results.
- [ ] Set `VERSION` to 0.01, which releases it.

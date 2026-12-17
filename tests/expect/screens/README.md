# Approved oracle screenshots

The scenarios of `scripts/oracle-compare` (docs/ORACLES.md,
"Scenarios") each take screenshots of an oracle interpreter running a
game. A screenshot a person has reviewed and approved is kept here, and
`make test` compares agi16 with it, with no oracle and no X display:

    scripts/oracle-compare agi16.exe OUTDIR approved [KIND]

The priority screens of the `qpri` games have their own approvals, by
picture, in `tests/expect/qpri/`.

## Keys

A screenshot shows what the oracle drew from a game and the keys it was
given, so it is named by a key: the SHA-256 of this text, a line each
(`scripts/screens.py`):

    agi16 screen key 1
    file: SHA256 NAME       each file of the game, by name
    action: MS KIND ARG     the oracle script's lines, up to and
                            including the screenshot's own

The `file:` and `action:` lines are those `scripts/oracle-shots` writes
in a run's `RUN.txt`, so a run's record shows which key each of its
screenshots has. A change to the game, or to anything the oracle was
given before the screenshot, gives a new key; a change after it does
not. Two screenshots of the same screen, from the same game and keys,
have one key (`ego window` and `quit window`).

`MANIFEST` lists every screenshot, `SCENARIO SHOT SHA256`, as
`scripts/screens-manifest --write` writes it; `make check` builds the
games and checks it. When a fixture or a scenario changes, the check
fails until the manifest is rewritten, and `--write` refuses while an
approved screenshot would belong to no screenshot: its screen may now
be different, so delete it and review the new one. Review every change
to the manifest.

## Approved screenshots

An approved screenshot is `KEY.KIND`, the capture (`AGI16CAP`) as the
oracle drew it, with a sidecar `KEY.KIND.oracle` in the format of
`tests/expect/qpri/README.md`: `reviewer`, `date`, `interpreter`,
`version`, `top` (the line its game area starts on) and any `note`s.
`KIND` names the interpreter:

| Kind | `interpreter:` |
|---|---|
| `sierra.cap` | `sierra-2.936` |
| `scummvm.cap` | `scummvm` |

To approve a screenshot from a run (`OUTDIR/SCENARIO/SHOT.cap`, which
`scripts/oracle-compare` decodes from the oracle's `SHOT.png`):

1. Look at `SHOT.png`, and the capture enlarged:
   `scripts/cap-diff --png review.png --scale 3 SHOT.cap`. Check it
   against what docs/ORACLES.md, "Scenarios", says the screenshot
   shows; that is what you approve, not that it matches agi16.
2. Copy it in:
   `scripts/screens-manifest --approve OUTDIR/SCENARIO SCENARIO SHOT KIND`.
   This works out the key from the run's own record, `RUN.txt` (its
   `file:` and `action:` lines up to the screenshot), and copies the
   capture to `tests/expect/screens/KEY.KIND` only if that is the
   screenshot's key now. A run whose game, keys or times before the
   screenshot were not the scenario's now, or that stopped, is refused:
   take the screenshot again.
3. Write `KEY.KIND.oracle`, with your name, the date, the interpreter's
   version (from `RUN.txt`), its `top`, and in a `note` what you
   checked.
4. `make check`, then `make test`, which compares agi16 with it.

`scripts/screens-manifest --expect SCENARIO SHOT KIND` prints an
approved screenshot's path, and `--top SCENARIO SHOT KIND` its `top`.

## In `make test`

`make test` runs
`oracle-compare --require-approved agi16.exe OUTDIR approved`. It
builds the games, works out each screenshot's key, and:

- checks the approvals and the manifest first, as `make check` does.
  A bad approval or sidecar, a stale manifest, or an approval that
  belongs to no screenshot now is an ERROR;
- runs agi16, and compares each approved screenshot (`sierra.cap`
  unless another kind is given) with agi16's own captures of it, with
  their variants, the game area from the sidecar's `top`. A map
  screenshot's approval must also match its hand-authored map; the map
  never stands in for agi16's capture;
- with `--require-approved`, which `make test` gives, every
  screenshot must have an approval: one with none is an ERROR. Without
  it, that is NOT APPROVED, which is no failure.

A DIFFER fails, as does an ERROR: agi16 no longer draws what was
approved.

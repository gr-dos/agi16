# The qpri oracle fixtures

`scripts/make-fixtures` builds one `qpri` game for each distinct picture
in the Questive fixtures (`tests/fixtures/`). Each game draws its
picture and runs `show.pri.screen`, so that 2.936 or ScummVM, run
locally, shows the picture's priority plane as the oracle for agi16's
(docs/ARCHITECTURE.md, "Oracles"). `tests/run.sh` runs each game listed
in `MANIFEST` once under agi16, as step 1000+N for `qpriN`
(`scripts/qpri-manifest --cases`).

The pictures are read from each game's PICDIR and VOL.0
(`qpri.extract` in `scripts/qpri.py`). Absent entries (`FF FF FF`) are
skipped, and the other pictures keep their PICDIR numbers. Only VOL.0 is
read. Anything else stops the check, and `scripts/make-fixtures`, with a
message naming the game and the picture:
- a PICDIR that is not whole 3-byte entries, or has more than 256;
- an entry in another volume;
- a header that is cut short, lacks the `12 34` signature, or names
  another volume;
- a payload that runs past the end of VOL.0;
- a VOL.0 that cannot be read, once a picture is present.

The names `qpri0`, `qpri1`, ... are conveniences. A picture's identity
is the SHA-256 of its exact payload, the bytes after its 5-byte VOL.0
header. It does not depend on the order in which the pictures are found.
`MANIFEST` records:

    revision QUESTIVE-REVISION
    next N
    NAME SHA256 BYTES SOURCE...

- `revision` is the Questive revision pinned in
  `tests/fixtures/README.md`.
- `next` is the number the next new name gets. It is above every name
  ever given, so a name dropped from the manifest is never given again,
  not even to the same picture.
- `SOURCE` is `game:N`, picture N of the game's PICDIR, sorted by game
  and number. A payload found in several games (for example `ego:0` and
  `world:0`) is listed once, with all of its sources.

## Approved oracles

An approved oracle for a picture is named after its hash, as
`SHA256.KIND`, for example `SHA256.pri.cap` for a capture of its
priority screen. `KIND` is everything after the hash, so that capture's
kind is `pri.cap`. A picture may have a priority-screen capture from
more than one interpreter, each its own kind: `pri.cap` is ScummVM's
(the first approved) and `sierra.pri.cap` is 2.936's. Beside each, a
sidecar `SHA256.KIND.oracle` records the review, one `key: value` per
line:

    reviewer: the person who reviewed the capture
    date: YYYY-MM-DD, the day of the review
    interpreter: sierra-2.936 or scummvm
    version: the interpreter's release, and for 2.936 the game it came with
    top: for a capture only, the screen line its game area starts on
    note: optional, any number of times

Each of the first four keys is required, once. A capture, a `KIND`
whose last part is `cap` (such as `pri.cap`), also requires `top`, once:
a whole number from 0 to 32, so that the game area's 168 lines fit on
the 200-line screen. Any other kind may not have `top`. `#` lines and blank
lines are ignored. Both files must be regular files. No other file may
be in this directory except `MANIFEST` and this README. The check
validates what the sidecar records. It cannot tell whether the review
took place.

Tests look an oracle up through the manifest with
`scripts/qpri-manifest --expect NAME KIND`, never by the `qpri` number
alone. For example, `scripts/qpri-manifest --expect qpri0 pri.cap`
prints the path of qpri0's approved priority-screen capture.

A capture is stored as the oracle drew it, so its game area need not
start on agi16's line, 0 (as 2.936 draws these games): ScummVM draws it
from line 16. A test that compares a capture's game area with agi16's
reads that line with `scripts/qpri-manifest --top NAME KIND` and takes
the oracle's game area from it, never assuming agi16's.

Commit only captures of agi16's own `qpri` games, taken locally, and
only what is allowed to be observed (docs/LICENSE-PROVENANCE.md). Never
commit the interpreter or any Sierra game file.

A valid manifest does not need approved oracles: `make check` passes
with none. The milestone 1 Oracles item is done only when every entry
has its approved oracles (docs/MILESTONE-1.md).

## When the fixtures change

`make check` runs `scripts/qpri-manifest`, which fails if:

- a payload in the manifest is missing;
- a payload is not in the manifest;
- a payload's size or sources differ from the manifest;
- the pinned revision differs from the manifest;
- an approved oracle or sidecar is malformed, has no partner, or
  belongs to no payload in the manifest.

`scripts/make-fixtures`, which `make test` runs, stops on the same
mismatches. An old oracle is therefore never compared with a new
picture.

To accept the change, in this order:

1. Read the differences that `scripts/qpri-manifest` lists.
2. Delete the approved oracles and sidecars of every payload that is
   gone or has changed. `--write` refuses to run while any are left,
   and leaves the manifest as it was.
3. Run `scripts/qpri-manifest --write` and review the change to
   `MANIFEST`. A payload already listed keeps its name. A new payload
   gets the next unused name.
4. Run `scripts/make-fixtures` to build the updated `qpri` games.
5. Capture each new or changed game under 2.936 or ScummVM, review it,
   and add its oracle and sidecar under the payload's hash.
6. Commit the manifest and the oracles in one PR. If step 5 has to wait,
   the manifest can be committed alone; those pictures are then not yet
   approved.

`tests/host/qpri.sh` checks all of this with small fixture trees:
- duplicate payloads, deterministic output, and the order the games are
  read in;
- payloads moved within VOL.0;
- extraction: sparse and full (256-entry) directories and offsets up to
  0xFFFFF, accepted; truncated directories, headers and payloads, bad
  signatures, other volumes and a missing VOL.0, each refused with its
  diagnostic;
- reordered, changed, missing and added pictures, and a different
  revision;
- names never given twice across successive rewrites;
- `--cases` with gaps in the names;
- valid, malformed, orphaned and stale approvals, and captures' `top`
  (missing, out of range, given twice, or on a kind that is not a
  capture) and `--top`;
- a refused `--write` leaving the manifest unchanged.

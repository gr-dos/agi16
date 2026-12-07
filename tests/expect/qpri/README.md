# The qpri oracle fixtures

`scripts/make-fixtures` builds one `qpri` game for each distinct picture
in the Questive fixtures (`tests/fixtures/`). Each game draws its
picture and runs `show.pri.screen`, so that 2.936 or ScummVM, run
locally, shows the picture's priority plane as the oracle for agi16's
(docs/ARCHITECTURE.md, "Oracles").

The names `qpri0`, `qpri1`, ... are conveniences. A picture's identity
is the SHA-256 of its exact payload, the bytes after its 5-byte VOL.0
header. It does not depend on the order in which the pictures are found.
`MANIFEST` records:

    revision QUESTIVE-REVISION
    NAME SHA256 BYTES SOURCE...

- `revision` is the Questive revision pinned in
  `tests/fixtures/README.md`.
- `SOURCE` is `game:N`, picture N of the game's PICDIR. A payload found
  in several games (for example `ego:0` and `world:0`) is listed once,
  with all of its sources.

## Approved oracles

An approved oracle for a picture is named after its hash, as
`SHA256.KIND`, for example `SHA256.pri.cap` for a capture of its
priority screen. A file `SHA256.KIND.oracle` beside it records who
reviewed it, when, and the interpreter and version it came from. Tests
look an oracle up through the manifest with
`scripts/qpri-manifest --expect NAME KIND`, never by the `qpri` number
alone.

Commit only captures of agi16's own `qpri` games, taken locally, and
only what is allowed to be observed (docs/LICENSE-PROVENANCE.md). Never
commit the interpreter or any Sierra game file.

## When the fixtures change

`make check` runs `scripts/qpri-manifest`, which fails if:

- a payload in the manifest is missing;
- a payload is not in the manifest;
- a payload's size or sources differ from the manifest;
- the pinned revision differs from the manifest;
- an approved oracle belongs to no payload in the manifest.

`scripts/make-fixtures`, which `make test` runs, stops on the same
mismatches. An old oracle is therefore never compared with a new
picture.

To accept the change:

1. Read the differences that `scripts/qpri-manifest` lists.
2. For each changed or new payload, capture and review its oracle again.
   Delete the approved files of a payload that is gone or has changed.
3. Run `scripts/qpri-manifest --write`. A payload already listed keeps
   its name. A new payload gets a name above every name in use, so a name
   never comes to mean a different picture. A payload that is gone loses
   its name.
4. Review the change to `MANIFEST`, and commit it with the oracles in
   one PR.

`tests/host/qpri.sh` checks this with small fixture trees: aliases,
deterministic output, payloads moved within VOL.0, reordered, changed,
missing and added pictures, a different revision, and approved oracles
found by hash or reported once stale.

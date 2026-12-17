"""Stable identities for the qpri oracle fixtures (tests/expect/qpri/).

The qpri games of scripts/make-fixtures show the priority screen of
each Questive fixture picture, to be captured locally under 2.936 or
ScummVM as the oracle for its priority plane. A picture's identity is
the SHA-256 of its exact payload (the bytes after the 5-byte VOL.0
header), not its place in discovery order: tests/expect/qpri/MANIFEST
names each payload and lists every game and PICDIR number it comes
from, and approved oracle files are named by that hash. A picture that
changes, disappears, appears or moves makes the check fail, so that its
oracle is reviewed and the manifest rewritten by a person
(tests/expect/qpri/README.md).

This is a host-side test module. It is not part of agi16.exe.
"""

import hashlib
import os
import re

GAMES = ("room", "ego", "world")
TOP = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                   ".."))
FIXTURES = os.path.join(TOP, "tests", "fixtures")
QPRI = os.path.join(TOP, "tests", "expect", "qpri")
MANIFEST = os.path.join(QPRI, "MANIFEST")
NAME = re.compile(r"qpri(0|[1-9][0-9]*)$")
SHA = re.compile(r"[0-9a-f]{64}$")


class QpriError(Exception):
    pass


def sha256(data):
    return hashlib.sha256(data).hexdigest()


HEADER = b"\x12\x34"
MAX_ENTRIES = 256


def extract(fixtures=FIXTURES, games=GAMES):
    """Every picture of the games, in discovery order: a list of
    (game, PICDIR number, payload). Absent entries (FF FF FF) are
    skipped. Anything else that is not a whole picture in VOL.0 is a
    QpriError naming the game and the picture: a PICDIR that is not
    whole entries, or has more than 256; an entry in another volume
    (only VOL.0 is read); a header cut short, without the 12 34
    signature, or naming another volume; a payload that runs past the
    end of VOL.0; a VOL.0 that cannot be read. VOL.0 is read only once a
    picture is present."""
    pics = []
    for game in games:
        with open(os.path.join(fixtures, game, "PICDIR"), "rb") as f:
            picdir = f.read()
        if len(picdir) % 3:
            raise QpriError("%s: PICDIR is %d bytes, not a multiple of 3 "
                            "(picture %d is cut short)"
                            % (game, len(picdir), len(picdir) // 3))
        if len(picdir) // 3 > MAX_ENTRIES:
            raise QpriError("%s: PICDIR has %d entries, more than %d"
                            % (game, len(picdir) // 3, MAX_ENTRIES))
        vol = None
        for i in range(0, len(picdir), 3):
            num = i // 3
            where = "%s: picture %d" % (game, num)
            b0, b1, b2 = picdir[i:i + 3]
            if (b0, b1, b2) == (0xFF, 0xFF, 0xFF):
                continue
            if b0 >> 4 != 0:
                raise QpriError("%s: in VOL.%d; only VOL.0 is supported"
                                % (where, b0 >> 4))
            if vol is None:
                try:
                    with open(os.path.join(fixtures, game, "VOL.0"),
                              "rb") as f:
                        vol = f.read()
                except OSError as e:
                    raise QpriError("%s: cannot read VOL.0: %s"
                                    % (where, e.strerror or e))
            off = (b0 & 0x0F) << 16 | b1 << 8 | b2
            head = vol[off:off + 5]
            if len(head) < 5:
                raise QpriError("%s: the header at 0x%X is cut short "
                                "(VOL.0 is %d bytes)" % (where, off, len(vol)))
            if head[:2] != HEADER:
                raise QpriError("%s: no 12 34 signature at 0x%X (found "
                                "%02X %02X)" % (where, off, head[0], head[1]))
            if head[2] != 0:
                raise QpriError("%s: the header at 0x%X names VOL.%d, not "
                                "VOL.0" % (where, off, head[2]))
            n = int.from_bytes(head[3:5], "little")
            if off + 5 + n > len(vol):
                raise QpriError("%s: the %d-byte payload at 0x%X runs past "
                                "the end of VOL.0 (%d bytes)"
                                % (where, n, off + 5, len(vol)))
            pics.append((game, num, vol[off + 5:off + 5 + n]))
    return pics


def source_key(source):
    game, num = source.rsplit(":", 1)
    return game, int(num)


def group(pics):
    """{sha256: (payload, [source, ...])}, a source being "game:N", the
    sources sorted by game and number whatever the discovery order."""
    by = {}
    for game, num, payload in pics:
        h = sha256(payload)
        by.setdefault(h, (payload, []))[1].append("%s:%d" % (game, num))
    for _, sources in by.values():
        sources.sort(key=source_key)
    return by


def fixtures_revision(fixtures=FIXTURES):
    """The pinned Questive revision in the fixtures' README.md."""
    path = os.path.join(fixtures, "README.md")
    try:
        text = open(path).read()
    except OSError:
        return None
    m = re.search(r"\*\*Questive revision:\*\*\s*`([0-9a-f]{40})`", text)
    return m.group(1) if m else None


def number(name):
    return int(NAME.match(name).group(1))


def read_manifest(path=MANIFEST):
    """(revision, next, [(name, sha256, size, [source, ...]), ...]):
    next is the number the next new name gets, above every name ever
    given, so that a retired name is never given again."""
    revision = nxt = None
    entries = []
    names = set()
    hashes = set()
    for i, line in enumerate(open(path), 1):
        where = "%s:%d" % (path, i)
        line = line.split("#", 1)[0].split()
        if not line:
            continue
        if line[0] in ("revision", "next"):
            if len(line) != 2:
                raise QpriError("%s: %s takes one value" % (where, line[0]))
            if line[0] == "revision":
                if revision is not None:
                    raise QpriError("%s: a second revision" % where)
                revision = line[1]
            else:
                if nxt is not None or not line[1].isdigit():
                    raise QpriError("%s: one next, a number" % where)
                nxt = int(line[1])
            continue
        if len(line) < 4:
            raise QpriError("%s: expected NAME SHA256 BYTES SOURCE..."
                            % where)
        name, h, size, sources = line[0], line[1], line[2], line[3:]
        if not NAME.match(name):
            raise QpriError("%s: %s is not a qpri name" % (where, name))
        if not SHA.match(h):
            raise QpriError("%s: %s is not a SHA-256" % (where, h))
        if not size.isdigit():
            raise QpriError("%s: %s is not a size" % (where, size))
        for src in sources:
            if not re.match(r"[A-Za-z0-9_-]+:(0|[1-9][0-9]*)$", src):
                raise QpriError("%s: %s is not a game:N source"
                                % (where, src))
        if name in names or h in hashes:
            raise QpriError("%s: %s or its hash is listed twice"
                            % (where, name))
        names.add(name)
        hashes.add(h)
        entries.append((name, h, int(size), sorted(sources, key=source_key)))
    if revision is None:
        raise QpriError("%s: no revision line" % path)
    if nxt is None:
        raise QpriError("%s: no next line" % path)
    if any(number(n) >= nxt for n in names):
        raise QpriError("%s: next %d is not above every name" % (path, nxt))
    return revision, nxt, entries


def write_manifest(revision, nxt, entries):
    out = ["# The qpri oracle fixtures (tests/expect/qpri/README.md):",
           "# NAME SHA256-of-payload BYTES SOURCE... (game:PICDIR number);",
           "# next is the number of the next new name (names are never reused).",
           "# Written by scripts/qpri-manifest --write; review every change.",
           "revision %s" % revision,
           "next %d" % nxt]
    for name, h, size, sources in entries:
        out.append("%s %s %d %s" % (name, h, size, " ".join(sources)))
    return "\n".join(out) + "\n"


# An approved oracle's sidecar, SHA256.KIND.oracle: "key: value" lines,
# each required key once; note lines are optional. A capture (a KIND
# whose last part is cap) also needs top, the screen line its game area
# starts on: 0 to 32, since the 168 lines must fit in 200; other kinds
# may not have it
ORACLE_KEYS = ("reviewer", "date", "interpreter", "version")
CAPTURE_KEYS = ("top",)
MAX_TOP = 200 - 168
INTERPRETERS = ("sierra-2.936", "scummvm")
KIND = re.compile(r"[a-z0-9]+(\.[a-z0-9]+)*$")
OTHER_FILES = ("MANIFEST", "README.md")


def read_oracle(path):
    """The sidecar's fields, or QpriError naming what is wrong. top, for
    a capture, is returned as an int."""
    fields = {}
    name = os.path.basename(path)
    kind = name[:-len(".oracle")].partition(".")[2]
    capture = kind.split(".")[-1] == "cap"
    required = ORACLE_KEYS + (CAPTURE_KEYS if capture else ())
    for i, line in enumerate(open(path), 1):
        line = line.rstrip("\n")
        if not line.strip() or line.startswith("#"):
            continue
        key, sep, value = line.partition(":")
        key, value = key.strip(), value.strip()
        where = "%s:%d" % (os.path.basename(path), i)
        if not sep or not value:
            raise QpriError("%s: expected KEY: VALUE" % where)
        if key == "note":
            continue
        if key in CAPTURE_KEYS and not capture:
            raise QpriError("%s: %s is only for a capture (KIND ending in "
                            "cap)" % (where, key))
        if key not in required:
            raise QpriError("%s: unknown key %s" % (where, key))
        if key in fields:
            raise QpriError("%s: %s given twice" % (where, key))
        fields[key] = value
    for key in required:
        if key not in fields:
            raise QpriError("%s: no %s" % (name, key))
    if capture:
        top = fields["top"]
        if not re.match(r"(0|[1-9][0-9]?)$", top) or int(top) > MAX_TOP:
            raise QpriError("%s: top %s is not a line from 0 to %d"
                            % (name, top, MAX_TOP))
        fields["top"] = int(top)
    if not re.match(r"[0-9]{4}-[0-9]{2}-[0-9]{2}$", fields["date"]):
        raise QpriError("%s: date %s is not YYYY-MM-DD"
                        % (os.path.basename(path), fields["date"]))
    if fields["interpreter"] not in INTERPRETERS:
        raise QpriError("%s: interpreter %s is not one of %s"
                        % (os.path.basename(path), fields["interpreter"],
                           ", ".join(INTERPRETERS)))
    return fields


def approved_files(qpri=QPRI):
    """({sha256: [KIND, ...]}, [problem, ...]) for the approved oracles:
    each SHA256.KIND a regular file with a valid SHA256.KIND.oracle
    sidecar beside it. Any other file but MANIFEST and README.md is a
    problem, as is a sidecar with no oracle."""
    approved, errs = {}, []
    if not os.path.isdir(qpri):
        return approved, errs
    files = sorted(os.listdir(qpri))
    for f in files:
        path = os.path.join(qpri, f)
        if f in OTHER_FILES:
            continue
        h, _, kind = f.partition(".")
        if not SHA.match(h) or not KIND.match(kind):
            errs.append("%s: not SHA256.KIND or SHA256.KIND.oracle" % f)
            continue
        if not os.path.isfile(path) or os.path.islink(path):
            errs.append("%s: not a regular file" % f)
            continue
        if kind == "oracle":
            errs.append("%s: not SHA256.KIND or SHA256.KIND.oracle" % f)
        elif kind.endswith(".oracle"):
            if f[:-len(".oracle")] not in files:
                errs.append("%s: a sidecar with no oracle" % f)
        else:
            side = path + ".oracle"
            if f + ".oracle" not in files:
                errs.append("%s: no %s.oracle sidecar" % (f, f))
                continue
            if not os.path.isfile(side) or os.path.islink(side):
                continue  # reported as that file's own problem
            try:
                read_oracle(path + ".oracle")
            except (OSError, UnicodeDecodeError, QpriError) as e:
                errs.append(str(e))
                continue
            approved.setdefault(h, []).append(kind)
    return approved, errs


def check(pics, revision, entries, approved, fixtures_rev):
    """Every problem with the manifest against the pictures and the
    approved oracles (approved_files), as a list of messages (empty if
    it matches)."""
    approved, errs = approved[0], list(approved[1])
    by = group(pics)
    if fixtures_rev is None:
        errs.append("the fixtures' README.md names no Questive revision")
    elif fixtures_rev != revision:
        errs.append("the fixtures are Questive %s, the manifest records %s"
                    % (fixtures_rev, revision))
    listed = set()
    for name, h, size, sources in entries:
        listed.add(h)
        if h not in by:
            errs.append("%s: no fixture picture has payload %s (%s)"
                        % (name, h, " ".join(sources)))
            continue
        payload, got = by[h]
        if len(payload) != size:
            errs.append("%s: %d bytes, the manifest says %d"
                        % (name, len(payload), size))
        if got != sources:
            errs.append("%s: comes from %s, the manifest says %s"
                        % (name, " ".join(got), " ".join(sources)))
    for h, (payload, sources) in by.items():
        if h not in listed:
            errs.append("%s: payload %s (%d bytes) is not in the manifest"
                        % (" ".join(sources), h, len(payload)))
    for h, kinds in approved.items():
        if h not in listed:
            errs.append("approved %s: no manifest entry has payload %s; "
                        "remove it, and review the oracle again for the "
                        "new payload"
                        % (", ".join("%s.%s" % (h, k) for k in kinds), h))
    return errs


def update(pics, revision, nxt, entries):
    """(revision, next, entries) for the pictures, keeping each known
    payload's name. New payloads, taken in order of their first source,
    get names from next on, so that no name is ever given twice."""
    by = group(pics)
    known = {h: name for name, h, _, _ in entries}
    out = []
    for h, (payload, sources) in sorted(by.items(),
                                        key=lambda e: source_key(e[1][1][0])):
        name = known.get(h)
        if name is None:
            name = "qpri%d" % nxt
            nxt += 1
        out.append((name, h, len(payload), sources))
    out.sort(key=lambda e: number(e[0]))
    return revision, nxt, out


def resolve(fixtures=FIXTURES, manifest=MANIFEST, games=GAMES, qpri=QPRI):
    """[(name, payload), ...] in manifest order, once the manifest
    matches the fixtures and the approved oracles; QpriError otherwise."""
    pics = extract(fixtures, games)
    revision, _, entries = read_manifest(manifest)
    errs = check(pics, revision, entries, approved_files(qpri),
                 fixtures_revision(fixtures))
    if errs:
        raise QpriError("%s does not match the fixtures:\n  %s\n"
                        "see tests/expect/qpri/README.md"
                        % (manifest, "\n  ".join(errs)))
    by = group(pics)
    return [(name, by[h][0]) for name, h, _, _ in entries]


# The DOS test cases of tests/run.sh, one per manifest entry: step
# STEP_BASE + N for qpriN, and 8.3 file names built from N
STEP_BASE = 1000
MAX_NUMBER = 8999


def cases(entries):
    """[(name, step, N), ...]"""
    out = []
    for name, _, _, _ in entries:
        n = number(name)
        if n > MAX_NUMBER:
            raise QpriError("%s: tests/run.sh has steps for qpri0 to qpri%d"
                            % (name, MAX_NUMBER))
        out.append((name, STEP_BASE + n, n))
    return out

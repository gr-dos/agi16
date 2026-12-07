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


def extract(fixtures=FIXTURES, games=GAMES):
    """Every picture of the games, in discovery order: a list of
    (game, PICDIR number, payload)."""
    pics = []
    for game in games:
        with open(os.path.join(fixtures, game, "PICDIR"), "rb") as f:
            picdir = f.read()
        with open(os.path.join(fixtures, game, "VOL.0"), "rb") as f:
            vol = f.read()
        for i in range(0, len(picdir), 3):
            b0, b1, b2 = picdir[i:i + 3]
            if b0 >> 4 != 0:
                raise QpriError("%s: picture %d is outside VOL.0"
                                % (game, i // 3))
            off = (b0 & 0x0F) << 16 | b1 << 8 | b2
            if vol[off:off + 3] != b"\x12\x34\x00":
                raise QpriError("%s: picture %d: no VOL.0 header at 0x%X"
                                % (game, i // 3, off))
            n = int.from_bytes(vol[off + 3:off + 5], "little")
            pics.append((game, i // 3, vol[off + 5:off + 5 + n]))
    return pics


def group(pics):
    """{sha256: (payload, [source, ...])}, a source being "game:N"."""
    by = {}
    for game, num, payload in pics:
        h = sha256(payload)
        by.setdefault(h, (payload, []))[1].append("%s:%d" % (game, num))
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


def read_manifest(path=MANIFEST):
    """(revision, [(name, sha256, size, [source, ...]), ...])"""
    revision = None
    entries = []
    names = set()
    hashes = set()
    for i, line in enumerate(open(path), 1):
        where = "%s:%d" % (path, i)
        line = line.split("#", 1)[0].split()
        if not line:
            continue
        if line[0] == "revision":
            if len(line) != 2 or revision is not None:
                raise QpriError("%s: one revision, with one value" % where)
            revision = line[1]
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
        if name in names or h in hashes:
            raise QpriError("%s: %s or its hash is listed twice"
                            % (where, name))
        names.add(name)
        hashes.add(h)
        entries.append((name, h, int(size), sources))
    if revision is None:
        raise QpriError("%s: no revision line" % path)
    return revision, entries


def write_manifest(revision, entries):
    out = ["# The qpri oracle fixtures (tests/expect/qpri/README.md):",
           "# NAME SHA256-of-payload BYTES SOURCE... (game:PICDIR number).",
           "# Written by scripts/qpri-manifest --write; review every change.",
           "revision %s" % revision]
    for name, h, size, sources in entries:
        out.append("%s %s %d %s" % (name, h, size, " ".join(sources)))
    return "\n".join(out) + "\n"


def approved_files(qpri=QPRI):
    """{sha256: [file, ...]} for the approved oracle files, named
    SHA256.KIND."""
    files = {}
    if not os.path.isdir(qpri):
        return files
    for f in sorted(os.listdir(qpri)):
        h = f.split(".", 1)[0]
        if SHA.match(h):
            files.setdefault(h, []).append(f)
    return files


def check(pics, revision, entries, approved, fixtures_rev):
    """Every problem with the manifest against the pictures and the
    approved files, as a list of messages (empty if it matches)."""
    errs = []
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
    for h, files in approved.items():
        if h not in listed:
            errs.append("approved %s: no manifest entry has payload %s; "
                        "review the oracle again for the new payload"
                        % (", ".join(files), h))
    return errs


def update(pics, revision, entries):
    """The manifest for the pictures at the given revision, keeping each
    known payload's name. New payloads get names after the highest in use, so a name
    never comes to mean a payload it did not before."""
    by = group(pics)
    known = {h: name for name, h, _, _ in entries}
    top = max([int(NAME.match(n).group(1)) for n, _, _, _ in entries],
              default=-1)
    out = []
    for h, (payload, sources) in by.items():
        name = known.get(h)
        if name is None:
            top += 1
            name = "qpri%d" % top
        out.append((name, h, len(payload), sources))
    out.sort(key=lambda e: int(NAME.match(e[0]).group(1)))
    return revision, out


def resolve(fixtures=FIXTURES, manifest=MANIFEST, games=GAMES, qpri=QPRI):
    """[(name, payload), ...] in manifest order, once the manifest
    matches the fixtures and the approved files; QpriError otherwise."""
    pics = extract(fixtures, games)
    revision, entries = read_manifest(manifest)
    errs = check(pics, revision, entries, approved_files(qpri),
                 fixtures_revision(fixtures))
    if errs:
        raise QpriError("%s does not match the fixtures:\n  %s\n"
                        "review the qpri oracles, then run "
                        "scripts/qpri-manifest --write "
                        "(tests/expect/qpri/README.md)"
                        % (manifest, "\n  ".join(errs)))
    by = group(pics)
    return [(name, by[h][0]) for name, h, _, _ in entries]

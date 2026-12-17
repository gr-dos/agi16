"""Approved oracle screenshots of the scenarios (tests/expect/screens/,
README.md there): each screenshot named by a key, the SHA-256 of what
the oracle was given up to it, so that an approval never outlives the
screen it was made for.

A screen's key is the SHA-256 of this text, a line each:

    agi16 screen key 1
    file: SHA256 NAME       each regular file of the game, by name
    action: MS KIND ARG     the oracle script's lines, up to and
                            including the screenshot's own

The files are hashed as scripts/oracle-shots records them in RUN.txt,
so a run's record shows which key its screenshots have. A change to the
game, or to the keys or times before the screenshot, gives a new key;
lines after it do not.

This is a host-side test module. It is not part of agi16.exe.
"""

import hashlib
import os
import re
import shutil
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import qpri  # noqa: E402
import scenarios  # noqa: E402

SCREENS = os.path.join(scenarios.TOP, "tests", "expect", "screens")
MANIFEST = os.path.join(SCREENS, "MANIFEST")
KEY_VERSION = "agi16 screen key 1"
# an approved screenshot's kind: INTERPRETER.cap, and the interpreter
# its sidecar must name
KINDS = {"sierra.cap": "sierra-2.936", "scummvm.cap": "scummvm"}
ENTRY = re.compile(r"([a-z0-9]+) ([A-Za-z0-9_-]+) ([0-9a-f]{64})$")


class ScreensError(Exception):
    pass


def sha256_file(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def key(game_dir, script, shot):
    """The key of the screenshot shot of an oracle script (lines) run on
    the game in game_dir."""
    lines = [KEY_VERSION]
    for f in sorted(os.listdir(game_dir)):
        path = os.path.join(game_dir, f)
        if os.path.isfile(path):
            lines.append("file: %s %s" % (sha256_file(path), f))
    for line in script:
        words = line.split("#")[0].split()
        if not words:
            continue
        lines.append("action: " + " ".join(words))
        if words[1:] == ["shot", shot]:
            break
    else:
        raise ScreensError("no screenshot %s in the script" % shot)
    return hashlib.sha256(("\n".join(lines) + "\n").encode()).hexdigest()


def entries_of(games, names=None):
    """[(scenario, shot, key)] of every scenario's screenshots, with the
    games in the directory games."""
    out = []
    for name in names or scenarios.SCENARIOS:
        game = scenarios.SCENARIOS[name][0]
        script = scenarios.oracle_script(name)
        for shot in scenarios.shots(name):
            out.append((name, shot, key(os.path.join(games, game), script,
                                        shot)))
    return out


def built_entries(games=None):
    """entries_of the games in games, or of games built here (and
    removed) if None."""
    if games is not None:
        return entries_of(games)
    tmp = tempfile.mkdtemp(prefix="screens.")
    try:
        problem = scenarios.build_games(tmp)
        if problem:
            raise ScreensError("make-fixtures: %s" % problem)
        return entries_of(tmp)
    finally:
        shutil.rmtree(tmp)


def read_manifest(path=MANIFEST):
    """[(scenario, shot, key)] in the manifest's order."""
    out = []
    try:
        lines = open(path).read().splitlines()
    except OSError as e:
        raise ScreensError("%s: %s" % (path, e.strerror))
    for n, line in enumerate(lines, 1):
        if not line.strip() or line.startswith("#"):
            continue
        m = ENTRY.match(line)
        if not m:
            raise ScreensError("%s:%d: expected SCENARIO SHOT SHA256, not %r"
                               % (path, n, line))
        out.append(m.groups())
    return out


def manifest_text(entries):
    head = ["# The scenarios' screenshots, each named by its key",
            "# (tests/expect/screens/README.md): SCENARIO SHOT SHA256.",
            "# Written by scripts/screens-manifest --write; review every "
            "change."]
    return "\n".join(head + ["%s %s %s" % e for e in entries]) + "\n"


def approvals(directory=SCREENS):
    """({key: [KIND, ...]}, [problem, ...]): qpri.approved_files' checks,
    and each kind one of KINDS, whose interpreter its sidecar names."""
    approved, errs = qpri.approved_files(directory)
    for k, kinds in approved.items():
        for kind in kinds:
            f = "%s.%s" % (k, kind)
            if kind not in KINDS:
                errs.append("%s: kind %s is not one of %s"
                            % (f, kind, ", ".join(sorted(KINDS))))
                continue
            fields = qpri.read_oracle(os.path.join(directory, f + ".oracle"))
            if fields["interpreter"] != KINDS[kind]:
                errs.append("%s.oracle: interpreter %s, but a %s is %s's"
                            % (f, fields["interpreter"], kind, KINDS[kind]))
    return approved, errs


def check(computed, listed, approved):
    """The problems: the manifest against the screenshots' keys now, and
    approvals that belong to no screenshot now."""
    errs = []
    now = {(s, n): k for s, n, k in computed}
    was = {}
    for s, n, k in listed:
        if (s, n) in was:
            errs.append("%s %s: listed twice" % (s, n))
        was[(s, n)] = k
    for sn, k in now.items():
        if sn not in was:
            errs.append("%s %s: not in the manifest (key %s)" % (sn + (k,)))
        elif was[sn] != k:
            errs.append("%s %s: key %s, the manifest says %s (the game or "
                        "the script changed)" % (sn + (k, was[sn])))
    for sn in was:
        if sn not in now:
            errs.append("%s %s: in the manifest, but no such screenshot"
                        % sn)
    # an approval belongs to a screenshot as it is now: one whose game
    # or script changed is stale, whatever the manifest still says
    keys = set(now.values())
    for k in sorted(approved):
        if k not in keys:
            errs.append("approved %s.*: no screenshot has key %s now"
                        % (k, k))
    return errs


def lookup(directory, k, kind):
    """(path, top) of the approved kind for key k, or None."""
    approved, _ = qpri.approved_files(directory)
    if kind not in approved.get(k, []):
        return None
    path = os.path.join(directory, "%s.%s" % (k, kind))
    return path, qpri.read_oracle(path + ".oracle")["top"]

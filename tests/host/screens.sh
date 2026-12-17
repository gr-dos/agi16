#!/bin/sh
#
# The approved oracle screenshots (tests/expect/screens/README.md):
# scripts/screens.py's key must change with the game and with the
# oracle script up to the screenshot, and only then;
# scripts/screens-manifest must accept a manifest it wrote, report each
# kind of mismatch, refuse to rewrite while an approval would be left
# behind, check each approval's sidecar and kind, and look approvals up;
# scripts/oracle-compare's approved mode must need no display, refuse
# bad arguments, report a screenshot with no approval as NOT APPROVED
# and a failed agi16 run as an error. Games here are small directories
# of made-up files, except where oracle-compare builds the real ones.
# Run by `make check`.

set -u

top=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/agi16-screens.XXXXXX")
trap 'rm -rf "$work"' EXIT

python3 -I - "$top" "$work" <<'PY'
import importlib.machinery, importlib.util, os, shutil, subprocess, sys

top, work = sys.argv[1], sys.argv[2]
os.chdir(work)
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(top, "scripts"))
import scenarios  # noqa: E402
import screens  # noqa: E402
passed = failed = 0


def ok(name, cond, detail=""):
    global passed, failed
    if cond:
        passed += 1
    else:
        failed += 1
        print("FAIL: %s%s" % (name, "\n    " + detail.replace("\n", "\n    ")
                              if detail else ""))


def run(tool, *args, env=None):
    r = subprocess.run((sys.executable, "-I", os.path.join(top, "scripts",
                                                           tool)) + args,
                       capture_output=True, text=True,
                       env=env or dict(os.environ, DISPLAY=""))
    return r.returncode, r.stdout + r.stderr


# ------------------------------------------------------------------
# the key

os.mkdir("g")
open("g/LOGDIR", "wb").write(b"logic")
open("g/VOL.0", "wb").write(b"volume")
os.mkdir("g/sub")                       # not a file: not part of the key
SCRIPT = ["3000 shot window", "3500 key Return  # a comment", "",
          "5000 shot start", "5500 key Up"]
k = screens.key("g", SCRIPT, "start")
ok("key: the same each time", k == screens.key("g", SCRIPT, "start"))
ok("key: a later line changes nothing",
   k == screens.key("g", SCRIPT[:4] + ["6000 key Down"], "start"))
ok("key: a comment changes nothing",
   k == screens.key("g", [l.split("#")[0] for l in SCRIPT], "start"))
ok("key: an earlier key changes it",
   k != screens.key("g", ["3000 shot window", "3500 key Escape",
                          "5000 shot start"], "start"))
ok("key: an earlier time changes it",
   k != screens.key("g", ["3000 shot window", "3600 key Return",
                          "5000 shot start"], "start"))
ok("key: each shot its own", k != screens.key("g", SCRIPT, "window"))
open("g/VOL.0", "wb").write(b"volume2")
ok("key: a changed game file changes it", k != screens.key("g", SCRIPT,
                                                            "start"))
open("g/VOL.0", "wb").write(b"volume")
os.rename("g/VOL.0", "g/VOL.1")
ok("key: a renamed game file changes it", k != screens.key("g", SCRIPT,
                                                            "start"))
os.rename("g/VOL.1", "g/VOL.0")
try:
    screens.key("g", SCRIPT, "nosuch")
    ok("key: a shot not in the script is refused", False)
except screens.ScreensError as e:
    ok("key: a shot not in the script is refused", "nosuch" in str(e), str(e))

# ------------------------------------------------------------------
# the manifest, with made-up games for every scenario

os.mkdir("games")
for game in sorted({s[0] for s in scenarios.SCENARIOS.values()}):
    os.mkdir(os.path.join("games", game))
    open(os.path.join("games", game, "LOGDIR"), "w").write(game)
os.mkdir("ok")


def sm(*args):
    return run("screens-manifest", "--games", "games", "--manifest",
               "MANIFEST", "--approved", "ok", *args)


rc, out = sm("--write")
ok("write", rc == 0 and os.path.exists("MANIFEST"), out)
good = open("MANIFEST").read()
rc, out = sm()
ok("check: the written manifest", rc == 0, out)
ok("the manifest lists every screenshot",
   len(screens.read_manifest("MANIFEST")) == sum(
       len(s[4]) for s in scenarios.SCENARIOS.values()))
rc, out = sm("--key", "ego", "up")
want = screens.key("games/ego", scenarios.oracle_script("ego"), "up")
ok("--key", rc == 0 and out.strip() == want, out)
rc, out = sm("--key", "ego", "nosuch")
ok("--key of no such screenshot", rc == 1 and "not in" in out, out)


def rejects(name, text):
    rc, out = sm()
    ok("check rejects " + name, rc == 1 and text in out, out)


open("games/ego/LOGDIR", "w").write("changed")
rejects("a changed game", "ego up: key ")
open("games/ego/LOGDIR", "w").write("ego")
open("MANIFEST", "w").write(good.replace("ego up ", "ego upp "))
rejects("an entry for no screenshot", "ego upp: in the manifest, but no such")
rejects("a screenshot not listed", "ego up: not in the manifest")
open("MANIFEST", "w").write(good + good.splitlines()[-1] + "\n")
rejects("an entry listed twice", "listed twice")
open("MANIFEST", "w").write(good + "nonsense\n")
rejects("a malformed line", "expected SCENARIO SHOT SHA256")
open("MANIFEST", "w").write(good)

# approvals: KEY.KIND with a sidecar naming the kind's interpreter
SIDE = ("reviewer: A Person\ndate: 2026-12-16\ninterpreter: %s\n"
        "version: v\ntop: %d\n")


def approve(k, kind="sierra.cap", interp="sierra-2.936", top_line=0,
            side=True):
    open("ok/%s.%s" % (k, kind), "wb").write(b"capture")
    if side:
        open("ok/%s.%s.oracle" % (k, kind), "w").write(SIDE % (interp,
                                                               top_line))


up = want
approve(up)
approve(up, "scummvm.cap", "scummvm", 16)
rc, out = sm()
ok("check: with approvals", rc == 0, out)
rc, out = sm("--expect", "ego", "up", "sierra.cap")
ok("--expect", rc == 0 and out.strip() == "ok/%s.sierra.cap" % up, out)
rc, out = sm("--top", "ego", "up", "scummvm.cap")
ok("--top", rc == 0 and out.strip() == "16", out)
rc, out = sm("--expect", "ego", "down", "sierra.cap")
ok("--expect with no approval", rc == 1 and "no approved" in out, out)
# one key, two screenshots: ego's and quit's first window are one screen
rc1, k1 = sm("--key", "ego", "window")
rc2, k2 = sm("--key", "quit", "window")
ok("the same screen has the same key", rc1 == rc2 == 0 and k1 == k2,
   k1 + k2)


def bad_approval(name, text, setup):
    shutil.rmtree("ok")
    os.mkdir("ok")
    setup()
    rejects(name, text)


bad_approval("a sierra.cap from ScummVM", "interpreter scummvm, but a "
             "sierra.cap is sierra-2.936's",
             lambda: approve(up, interp="scummvm"))
bad_approval("an unknown kind", "kind other.cap is not one of",
             lambda: approve(up, "other.cap"))
bad_approval("no sidecar", "no %s.sierra.cap.oracle sidecar" % up,
             lambda: approve(up, side=False))
bad_approval("no top", "no top", lambda: (
    approve(up), open("ok/%s.sierra.cap.oracle" % up, "w").write(
        (SIDE % ("sierra-2.936", 0)).replace("top: 0\n", ""))))
shutil.rmtree("ok")
os.mkdir("ok")

# a changed game leaves its approval stale: the check says so, --write
# refuses and leaves the manifest, until the approval is removed
approve(up)
open("games/ego/LOGDIR", "w").write("changed")
rejects("a stale approval", "approved %s.*: no screenshot has key"
        % up)
rc, out = sm("--write")
ok("write refuses while an approval would be stale",
   rc == 1 and "not written" in out and open("MANIFEST").read() == good,
   out)
os.remove("ok/%s.sierra.cap" % up)
os.remove("ok/%s.sierra.cap.oracle" % up)
rc, out = sm("--write")
ok("write, once the stale approval is gone", rc == 0
   and open("MANIFEST").read() != good, out)
rc, out = sm()
ok("check after the rewrite", rc == 0, out)
open("games/ego/LOGDIR", "w").write("ego")

# ------------------------------------------------------------------
# oracle-compare's approved mode

open("agi16.exe", "wb").write(b"MZ")
for name, args in (("--top with approved", ("--top", "8", "agi16.exe",
                                            "oc", "approved")),
                   ("an unknown kind", ("agi16.exe", "oc", "approved",
                                        "x.cap")),
                   ("--approved that is no directory",
                    ("--approved", "nodir", "agi16.exe", "oc",
                     "approved"))):
    rc, out = run("oracle-compare", *args)
    ok("oracle-compare refuses " + name, rc == 2 and not os.path.exists("oc"),
       out)

os.mkdir("none")
SHOTS = sum(len(scenarios.shots(n)) for n in scenarios.SCENARIOS)
rc, out = run("oracle-compare", "--approved", "none", "agi16.exe", "oc-none",
              "approved")
ok("approved, none: NOT APPROVED, no display needed, status 0",
   rc == 0 and out.rstrip().endswith("0 MATCH, 0 DIFFER, 0 ERROR, %d NOT "
                                     "APPROVED" % SHOTS)
   and os.path.exists("oc-none/REPORT.txt"), out)

# an approval for the real hello game's window: agi16 is run, here by a
# DOSBox-X that fails, which is an error
loader = importlib.machinery.SourceFileLoader(
    "oracle_compare", os.path.join(top, "scripts", "oracle-compare"))
oc = importlib.util.module_from_spec(
    importlib.util.spec_from_loader("oracle_compare", loader))
loader.exec_module(oc)
os.mkdir("real")
ok("the real games build", scenarios.build_games("real") is None)
hk = screens.key("real/hello", scenarios.oracle_script("hello"), "window")
os.mkdir("one")
open("one/%s.sierra.cap" % hk, "wb").write(b"capture")
open("one/%s.sierra.cap.oracle" % hk, "w").write(SIDE % ("sierra-2.936", 0))
found, errs = oc.approved_index("real", list(scenarios.SCENARIOS),
                                 "sierra.cap", "one")
ok("approved_index finds hello's window, and only it",
   [s for s, (k, hit) in found.items() if hit] == [("hello", "window")]
   and found[("hello", "window")] == (hk, ("one/%s.sierra.cap" % hk, 0))
   and not errs, str(found) + str(errs))
os.mkdir("bin")
open("bin/dosbox-x", "w").write("#!/bin/sh\nexit 3\n")
os.chmod("bin/dosbox-x", 0o755)
rc, out = run("oracle-compare", "--only", "hello,room", "--approved", "one",
              "agi16.exe", "oc-one", "approved",
              env=dict(os.environ, DISPLAY="",
                       PATH=os.path.join(work, "bin") + ":"
                       + os.environ["PATH"]))
ok("approved: a failed agi16 run is an error, status 1",
   rc == 1 and "DOSBox-X exited with status 3" in out
   and "window: ERROR" in out and "room (room):\n  window: NOT APPROVED"
   in out, out)

# --require-approved: a screenshot with no approval is an ERROR
rc, out = run("oracle-compare", "--require-approved", "--approved", "none",
              "agi16.exe", "oc-req-all", "approved")
ok("--require-approved, none approved: status 1",
   rc == 1 and out.rstrip().endswith("0 MATCH, 0 DIFFER, %d ERROR, 0 NOT "
                                     "APPROVED" % SHOTS), out)
rc, out = run("oracle-compare", "--only", "hello,room", "--require-approved",
              "--approved", "one", "agi16.exe", "oc-req-one", "approved",
              env=dict(os.environ, DISPLAY="",
                       PATH=os.path.join(work, "bin") + ":"
                       + os.environ["PATH"]))
ok("--require-approved, one missing: that one is an ERROR",
   rc == 1 and "room (room):\n  window: ERROR (no sierra.cap, and "
   "--require-approved)" in out, out)
rc, out = run("oracle-compare", "--require-approved", "agi16.exe", "oc-x",
              "agi16")
ok("--require-approved is only for approved",
   rc == 2 and "only for approved" in out, out)


# the approvals are checked when they are used, not only by make check
def bad_dir(name, files, text):
    d = "bad-" + name.replace(" ", "-")
    os.mkdir(d)
    for f, data in files.items():
        open(os.path.join(d, f), "w").write(data)
    rc, out = run("oracle-compare", "--only", "hello", "--approved", d,
                  "agi16.exe", "oc-" + d, "approved")
    ok("approved mode: " + name + " is an ERROR",
       rc == 1 and "ERROR approvals: " in out and text in out
       and "DOSBox-X" not in out, out)


bad_dir("no sidecar", {hk + ".sierra.cap": "capture"},
        "no %s.sierra.cap.oracle sidecar" % hk)
bad_dir("a wrong interpreter", {
    hk + ".sierra.cap": "capture",
    hk + ".sierra.cap.oracle": SIDE % ("scummvm", 0)},
    "but a sierra.cap is sierra-2.936's")
bad_dir("an approval of no screenshot", {
    "0" * 64 + ".sierra.cap": "capture",
    "0" * 64 + ".sierra.cap.oracle": SIDE % ("sierra-2.936", 0)},
    "no screenshot has key " + "0" * 64)

# a map scenario: agi16's own capture is compared with the approval, and
# the approval with the map; neither stands in for the other
import capfile  # noqa: E402
pk = screens.key("real/plines", scenarios.oracle_script("plines"), "pic")
approval = os.path.join(top, "tests", "expect", "screens",
                        pk + ".sierra.cap")
mine = os.path.join("real", oc.cap_name(0, 0, 1))


def judge(name):
    return oc.judge_approved("real", "j-" + name, 0, "plines", "pic",
                             approval, 0)


shutil.copy(approval, mine)
result, lines = judge("same")
ok("map scenario: agi16's capture the same", result == "MATCH"
   and "cap:1" in lines[0] and "against its map: MATCH" in lines[1],
   "\n".join(lines))
px = capfile.read_cap(approval)
px[50][100] = (px[50][100] + 1) % 16
px[50][101] = px[50][100]
open(mine, "wb").write(capfile.cap_bytes(px))
result, lines = judge("pixel")
ok("map scenario: a pixel of agi16's changed is a DIFFER",
   result == "DIFFER" and "against its map: MATCH" in "\n".join(lines),
   "\n".join(lines))
os.remove(mine)
result, lines = judge("missing")
ok("map scenario: no agi16 capture is an ERROR",
   result == "ERROR" and "agi16 did not capture it" in "\n".join(lines),
   "\n".join(lines))
open("bad-approval.cap", "wb").write(capfile.cap_bytes(px))
open(mine, "wb").write(capfile.cap_bytes(px))
result, lines = oc.judge_approved("real", "j-map", 0, "plines", "pic",
                                  "bad-approval.cap", 0)
ok("map scenario: an approval unlike its map is a DIFFER, though agi16 "
   "matches it", result == "DIFFER" and "MATCH cap:1" in lines[0]
   and "against its map: DIFFER" in "\n".join(lines), "\n".join(lines))

# --approve: the run's own record must give the screenshot's key now
uk = screens.key("real/ego", scenarios.oracle_script("ego"), "up")
os.makedirs("run/ego")
record = ["interpreter: dosbox", "game: /somewhere/ego"] + [
    "file: %s %s" % (screens.sha256_file(os.path.join("real/ego", f)), f)
    for f in sorted(os.listdir("real/ego"))] + [
    "action: " + a for a in scenarios.oracle_script("ego")]
open("run/ego/up.cap", "wb").write(b"capture")
os.mkdir("ap")


def approve_run(lines, name):
    open("run/ego/RUN.txt", "w").write("\n".join(lines) + "\n")
    return run("screens-manifest", "--approved", "ap", "--approve",
               "run/ego", "ego", "up", "sierra.cap")


rc, out = approve_run([l.replace("5500 key Up", "5600 key Up")
                       for l in record], "time")
ok("--approve refuses a run whose timing before the shot differs",
   rc == 1 and "the run's key is" in out and not os.listdir("ap"), out)
rc, out = approve_run([l.replace("5500 key Up", "5500 key Down")
                       for l in record], "key")
ok("--approve refuses a run whose keys before the shot differ",
   rc == 1 and "the run's key is" in out and not os.listdir("ap"), out)
rc, out = approve_run(record[:2] + record[3:], "file")
ok("--approve refuses a run with other game files",
   rc == 1 and "the run's key is" in out and not os.listdir("ap"), out)
rc, out = approve_run(record + ["error: the window went away"], "error")
ok("--approve refuses a run that stopped",
   rc == 1 and "the run stopped" in out and not os.listdir("ap"), out)
rc, out = approve_run([l.replace("32000 shot right", "33000 shot right")
                       for l in record], "after")
ok("--approve: a change after the shot does not matter",
   rc == 0 and os.listdir("ap") == [uk + ".sierra.cap"], out)
open("ap/%s.sierra.cap.oracle" % uk, "w").write(SIDE % ("sierra-2.936", 0))
rc, out = approve_run(record, "again")
ok("--approve will not overwrite", rc == 1 and "already approved" in out,
   out)

print("screens: %d passed, %d failed" % (passed, failed))
sys.exit(1 if failed else 0)
PY
rc=$?
if [ -e "$top/scripts/__pycache__" ]; then
    echo "FAIL: scripts/__pycache__ was written"
    rc=1
fi
exit $rc

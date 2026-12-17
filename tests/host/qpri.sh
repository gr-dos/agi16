#!/bin/sh
#
# The qpri oracle fixtures keep stable identities (scripts/qpri.py,
# tests/expect/qpri/README.md): the manifest names each picture by its
# payload's SHA-256, with every game and PICDIR number it comes from, so
# that adding, reordering or changing a picture cannot silently give an
# existing name, or an approved oracle, another picture. Small fixture
# trees are built here; the real fixtures are checked as well. Run by
# `make check`.

set -u

top=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/agi16-qpri.XXXXXX")
trap 'rm -rf "$work"' EXIT
pass=0
fail=0
qm="$top/scripts/qpri-manifest"
rev=0123456789abcdef0123456789abcdef01234567

ok() { pass=$((pass + 1)); }
not_ok() { echo "FAIL: $1"; fail=$((fail + 1)); }

# tree DIR [--reverse] [--rev R] GAME=PIC,PIC ...: a fixture tree whose
# games hold the pictures named (P, Q, ...; P! is P with its first byte
# changed), with a README.md naming Questive revision R. --reverse
# stores them in VOL.0 last first, so that only their offsets change.
tree() {
    python3 -I - "$@" <<'PY'
import os, sys
args = sys.argv[1:]
out = args.pop(0)
reverse, rev = False, "0123456789abcdef0123456789abcdef01234567"
while args and args[0].startswith("--"):
    a = args.pop(0)
    if a == "--reverse":
        reverse = True
    else:
        rev = args.pop(0)

def payload(tok):
    p = bytearray(("picture %s " % tok[0]).encode() * 3 + b"\xff")
    if tok.endswith("!"):
        p[0] ^= 1
    return bytes(p)

games = []
for spec in args:
    game, pics = spec.split("=")
    games.append(game)
    pics = [payload(t) for t in pics.split(",") if t]
    vol = b""
    offs = [0] * len(pics)
    order = range(len(pics))
    for i in (reversed(order) if reverse else order):
        offs[i] = len(vol)
        vol += b"\x12\x34\x00" + len(pics[i]).to_bytes(2, "little") + pics[i]
    os.makedirs(os.path.join(out, game))
    with open(os.path.join(out, game, "VOL.0"), "wb") as f:
        f.write(vol)
    with open(os.path.join(out, game, "PICDIR"), "wb") as f:
        f.write(b"".join(o.to_bytes(3, "big") for o in offs))
with open(os.path.join(out, "README.md"), "w") as f:
    f.write("- **Questive revision:** `%s`\n" % rev)
PY
}

# qm_in DIR ARGS...: scripts/qpri-manifest on DIR's tree, manifest
# (base.manifest) and approved oracles (ok/), games a and b
qm_in() {
    qm_d=$1
    shift
    python3 -I "$qm" --fixtures "$work/$qm_d" --manifest "$work/base.manifest" \
        --approved "$work/ok" --games a,b "$@"
}

# accepts NAME DIR: the manifest matches DIR's tree
accepts() {
    if qm_in "$2" > "$work/out" 2>&1; then ok
    else not_ok "$1: rejected"; sed 's/^/    /' "$work/out"; fi
}

# rejects NAME DIR TEXT: the manifest does not match, and says TEXT
rejects() {
    if qm_in "$2" > "$work/out" 2>&1; then
        not_ok "$1: accepted"
    elif grep -qF -- "$3" "$work/out"; then ok
    else not_ok "$1: no \"$3\""; sed 's/^/    /' "$work/out"; fi
}

# entry NAME LINE-START: the manifest has a line starting so
entry() {
    if grep -q "^$2" "$work/base.manifest"; then ok
    else not_ok "$1: no \"$2\""; sed 's/^/    /' "$work/base.manifest"; fi
}

sha() {
    python3 -I -c 'import hashlib, sys
t = sys.argv[1]
p = bytearray(("picture %s " % t[0]).encode() * 3 + b"\xff")
if t.endswith("!"):
    p[0] ^= 1
print(hashlib.sha256(p).hexdigest())' "$1"
}
P=$(sha P)
Q=$(sha Q)
R=$(sha R)
P2=$(sha 'P!')

mkdir "$work/ok"
tree "$work/base" a=P,Q b=Q,R
if qm_in base --write > "$work/out" 2>&1; then ok
else not_ok "write: failed"; sed 's/^/    /' "$work/out"; fi
cp "$work/base.manifest" "$work/first.manifest"

# duplicate payloads are listed once, with every source as an alias
entry aliases "qpri0 $P 31 a:0\$"
entry aliases "qpri1 $Q 31 a:1 b:0\$"
entry aliases "qpri2 $R 31 b:1\$"
entry revision "revision $rev\$"
entry next "next 3\$"
accepts base base

# deterministic: writing again changes nothing
qm_in base --write > /dev/null 2>&1
if cmp -s "$work/first.manifest" "$work/base.manifest"; then ok
else not_ok "write is not deterministic"; fi

# moving the payloads within VOL.0 changes no identity
tree "$work/moved" --reverse a=P,Q b=Q,R
accepts moved moved

# reordering a game's pictures moves the sources, and needs review; the
# rewritten manifest keeps every name on its payload
tree "$work/reorder" a=Q,P b=Q,R
rejects reorder reorder "qpri0: comes from a:1, the manifest says a:0"
qm_in reorder --write > /dev/null 2>&1
entry reorder "qpri0 $P 31 a:1\$"
entry reorder "qpri1 $Q 31 a:0 b:0\$"
cp "$work/first.manifest" "$work/base.manifest"

# a changed payload is not the old name's picture: the old name's
# payload is missing, the new one is unknown, and a new name is given
tree "$work/changed" a=P!,Q b=Q,R
rejects changed changed "qpri0: no fixture picture has payload $P (a:0)"
rejects changed changed "a:0: payload $P2 (31 bytes) is not in the manifest"
qm_in changed --write > /dev/null 2>&1
entry changed "qpri3 $P2 31 a:0\$"
if grep -q "^qpri0 " "$work/base.manifest"; then
    not_ok "changed: qpri0 kept for a payload that is gone"
else ok; fi
cp "$work/first.manifest" "$work/base.manifest"

# a missing picture, a new one, a new alias, another revision
tree "$work/missing" a=P,Q b=Q
rejects missing missing "qpri2: no fixture picture has payload $R (b:1)"
tree "$work/added" a=P,Q b=Q,R,S
rejects added added "b:2: payload"
tree "$work/alias" a=P,Q b=Q,R,P
rejects alias alias "qpri0: comes from a:0 b:2, the manifest says a:0"
tree "$work/rev" --rev 76543210fedcba9876543210fedcba9876543210 a=P,Q b=Q,R
rejects revision rev "the fixtures are Questive 7654"

# retired names are never given again: drop the highest, write, then
# add another payload, which gets a name above every one ever given
tree "$work/retire" a=P,Q b=Q
qm_in retire --write > /dev/null 2>&1
entry retire "next 3\$"
if grep -q "^qpri2 " "$work/base.manifest"; then not_ok "retire: qpri2 kept"
else ok; fi
tree "$work/readd" a=P,Q b=Q,S
qm_in readd --write > /dev/null 2>&1
S=$(sha S)
entry readd "qpri3 $S 31 b:1\$"
entry readd "next 4\$"
if grep -q "^qpri2 " "$work/base.manifest"; then
    not_ok "readd: retired qpri2 given again"
else ok; fi
cp "$work/base.manifest" "$work/readd.manifest"

# --cases: one DOS case per entry, gaps in the names included, each with
# its own step (tests/run.sh); names past the steps' range are refused
if [ "$(qm_in readd --cases 2>&1)" = "$(printf 'qpri0 1000 0\nqpri1 1001 1\nqpri3 1003 3')" ]
then ok; else not_ok "cases: wrong"; qm_in readd --cases; fi
sed 's/^qpri3 /qpri9000 /; s/^next 4$/next 9001/' "$work/readd.manifest" > "$work/base.manifest"
if qm_in readd --cases > "$work/out" 2>&1; then not_ok "cases: qpri9000 accepted"
elif grep -q "steps for qpri0 to qpri8999" "$work/out"; then ok
else not_ok "cases: qpri9000: wrong message"; sed 's/^/    /' "$work/out"; fi
if grep -n 'qpri[0-9]' "$top/tests/run.sh"; then
    not_ok "tests/run.sh names qpri games itself, not from --cases"
else ok; fi

# next must be above every name, and present
sed 's/^next 4$/next 3/' "$work/readd.manifest" > "$work/base.manifest"
rejects next readd "next 3 is not above every name"
sed '/^next /d' "$work/readd.manifest" > "$work/base.manifest"
rejects nonext readd "no next line"
cp "$work/first.manifest" "$work/base.manifest"

# the order the games are read in changes no source list or name
if qm_in base --games b,a > "$work/out" 2>&1; then ok
else not_ok "games b,a: rejected"; sed 's/^/    /' "$work/out"; fi
qm_in base --games b,a --write > /dev/null 2>&1
if cmp -s "$work/first.manifest" "$work/base.manifest"; then ok
else not_ok "games b,a: write changed the manifest"; fi
cp "$work/first.manifest" "$work/base.manifest"

# approved oracles: SHA256.KIND, with a SHA256.KIND.oracle sidecar
# recording the review, found by hash
sidecar='reviewer: A Person
date: 2026-12-06
interpreter: scummvm
version: 2.9.1
note: a test'
approve() {
    printf 'capture\n' > "$work/ok/$1.$2"
    printf '%s\n' "$sidecar" > "$work/ok/$1.$2.oracle"
}
approve "$P" pri
accepts approved base
if [ "$(qm_in base --expect qpri0 pri 2>&1)" = "$work/ok/$P.pri" ]; then ok
else not_ok "expect: qpri0's approved oracle not found"; fi
if qm_in base --expect qpri1 pri > /dev/null 2>&1; then
    not_ok "expect: qpri1 has no approved oracle, but one was given"
else ok; fi
if qm_in changed --expect qpri0 pri > /dev/null 2>&1; then
    not_ok "expect: an oracle was given for a changed payload"
else ok; fi

# bad_sidecar NAME TEXT EDIT: qpri0's sidecar with sed EDIT is rejected,
# by the check and by --expect, saying TEXT
bad_sidecar() {
    printf '%s\n' "$sidecar" | sed "$3" > "$work/ok/$P.pri.oracle"
    rejects "$1" base "$2"
    if qm_in base --expect qpri0 pri > /dev/null 2>&1; then
        not_ok "$1: --expect accepted it"
    else ok; fi
    approve "$P" pri
}
bad_sidecar noversion "$P.pri.oracle: no version" '/^version/d'
bad_sidecar noreviewer "$P.pri.oracle: no reviewer" '/^reviewer/d'
bad_sidecar date "date 6/12/2026 is not YYYY-MM-DD" 's|^date: .*|date: 6/12/2026|'
bad_sidecar interp "interpreter dosbox is not one of" 's/^interpreter: .*/interpreter: dosbox/'
bad_sidecar unknown "unknown key reviwer" 's/^reviewer/reviwer/'
bad_sidecar twice "reviewer given twice" '1p'
bad_sidecar empty "expected KEY: VALUE" 's/^version: .*/version:/'

# a capture (KIND ending in cap) also records top, the line its game
# area starts on (0 to 32), which --top prints; no other kind may
capside="$sidecar
top: 16"
printf 'capture\n' > "$work/ok/$P.pri.cap"
printf '%s\n' "$capside" > "$work/ok/$P.pri.cap.oracle"
accepts capture base
if [ "$(qm_in base --expect qpri0 pri.cap 2>&1)" = "$work/ok/$P.pri.cap" ]
then ok; else not_ok "capture: --expect did not find it"; fi
if [ "$(qm_in base --top qpri0 pri.cap 2>&1)" = 16 ]; then ok
else not_ok "capture: --top did not print 16"; fi
if qm_in base --top qpri0 pri > "$work/out" 2>&1; then
    not_ok "capture: --top accepted a kind that is not a capture"
elif grep -qF "pri is not a capture" "$work/out"; then ok
else not_ok "capture: --top, wrong message"; sed 's/^/    /' "$work/out"; fi
if qm_in base --top qpri1 pri.cap > /dev/null 2>&1; then
    not_ok "capture: --top gave a line for qpri1, which has no oracle"
else ok; fi
# bad_top NAME TEXT EDIT: qpri0's capture sidecar with sed EDIT is
# rejected, by the check and by --top, saying TEXT
bad_top() {
    printf '%s\n' "$capside" | sed "$3" > "$work/ok/$P.pri.cap.oracle"
    rejects "$1" base "$2"
    if qm_in base --top qpri0 pri.cap > /dev/null 2>&1; then
        not_ok "$1: --top accepted it"
    else ok; fi
}
bad_top notop "$P.pri.cap.oracle: no top" '/^top/d'
bad_top toobig "top 33 is not a line from 0 to 32" 's/^top: .*/top: 33/'
bad_top zero "top 016 is not a line from 0 to 32" 's/^top: .*/top: 016/'
bad_top sign "top -8 is not a line from 0 to 32" 's/^top: .*/top: -8/'
bad_top word "top line is not a line from 0 to 32" 's/^top: .*/top: line/'
bad_top twicetop "top given twice" '$p'
for t in 0 8 32; do
    printf '%s\n' "$capside" | sed "s/^top: .*/top: $t/" > "$work/ok/$P.pri.cap.oracle"
    if [ "$(qm_in base --top qpri0 pri.cap 2>&1)" = "$t" ]; then ok
    else not_ok "capture: top $t not accepted"; fi
done
rm "$work/ok/$P.pri.cap" "$work/ok/$P.pri.cap.oracle"
bad_sidecar nocapture "top is only for a capture" '$a top: 8'

# bad_file NAME TEXT COMMAND: after COMMAND in the approved directory,
# the check is rejected, saying TEXT
bad_file() {
    (cd "$work/ok" && eval "$3")
    rejects "$1" base "$2"
    rm -rf "$work/ok" && mkdir "$work/ok" && approve "$P" pri
}
bad_file nosidecar "$P.pri: no $P.pri.oracle sidecar" 'rm $P.pri.oracle'
bad_file orphan "$Q.pri.oracle: a sidecar with no oracle" 'printf "%s\n" "$sidecar" > $Q.pri.oracle'
bad_file name "x$P.pri: not SHA256.KIND" 'touch x$P.pri'
bad_file kind "$P.: not SHA256.KIND" 'touch $P.'
bad_file dir "$Q.pri: not a regular file" 'mkdir $Q.pri'
bad_file link "$Q.pri: not a regular file" 'ln -s $P.pri $Q.pri'
bad_file linkside "$Q.pri.oracle: not a regular file" 'cp $P.pri $Q.pri && ln -s $P.pri.oracle $Q.pri.oracle'
accepts clean base

# a changed payload leaves its approved oracle stale: --write refuses
# and leaves the manifest byte for byte, until the oracle is removed
cp "$work/base.manifest" "$work/before.manifest"
if qm_in changed --write > "$work/out" 2>&1; then
    not_ok "stale: --write succeeded with a stale oracle"
elif grep -qF "approved $P.pri: no manifest entry has payload $P" "$work/out"; then ok
else not_ok "stale: wrong message"; sed 's/^/    /' "$work/out"; fi
if cmp -s "$work/before.manifest" "$work/base.manifest" &&
        [ ! -e "$work/base.manifest.new" ]; then ok
else not_ok "stale: the failed --write changed the manifest"; fi
rm "$work/ok/$P.pri" "$work/ok/$P.pri.oracle"
if qm_in changed --write > /dev/null 2>&1; then ok
else not_ok "stale: --write failed once the oracle was removed"; fi
accepts reviewed changed
cp "$work/first.manifest" "$work/base.manifest"

# scripts/make-fixtures' resolution gives the names in manifest order
# and stops on a mismatch
resolve() {
    python3 -I - "$top/scripts" "$work/$1" "$work/base.manifest" "$work/ok" <<'PY'
import sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import qpri
try:
    for name, payload in qpri.resolve(sys.argv[2], sys.argv[3], ("a", "b"),
                                      sys.argv[4]):
        print(name, qpri.sha256(payload))
except qpri.QpriError as e:
    print("error:", e)
PY
}
if [ "$(resolve moved)" = "$(printf 'qpri0 %s\nqpri1 %s\nqpri2 %s' "$P" "$Q" "$R")" ]
then ok; else not_ok "resolve: wrong names"; resolve moved; fi
case $(resolve changed) in
    error:*) ok ;;
    *) not_ok "resolve: accepted a changed payload" ;;
esac

# extraction (issue #14): absent entries are skipped and keep the other
# pictures' numbers; a directory or volume that does not hold whole
# pictures in VOL.0 is refused, naming the game and the picture
# The cases end with "done N"; the shell checks the status, that line,
# and N results, so a run cut short cannot pass.
ext_cases=20
python3 -I - "$top/scripts" "$work/ext" > "$work/out" 2>&1 <<'PY'
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import qpri
out = sys.argv[2]

def ent(off, vol=0):
    return bytes([vol << 4 | off >> 16, off >> 8 & 0xFF, off & 0xFF])

def res(payload, vol=0, sig=b"\x12\x34", size=None):
    n = len(payload) if size is None else size
    return sig + bytes([vol]) + n.to_bytes(2, "little") + payload

A, B = b"\xf0\x01\xff", b"\xf0\x02\xf2\x03\xff"
VOL = res(A) + res(B)            # A at 0, B at 8
ABSENT = b"\xff\xff\xff"
# name: (PICDIR, VOL.0 or None for no file, [(number, payload)] or error)
cases = {
    "whole": (ent(0) + ent(8), VOL, [(0, A), (1, B)]),
    "sparse": (ABSENT + ent(8) + ABSENT + ent(0), VOL, [(1, B), (3, A)]),
    "allabsent": (ABSENT * 2, None, []),
    "empty": (b"", None, []),
    "duplicate": (ent(0) + ent(0), VOL, [(0, A), (1, A)]),
    # every entry, the last present: it keeps its number
    "full": (ABSENT * 255 + ent(8), VOL, [(255, B)]),
    # offsets that use the upper four bits, up to the largest (20 bits)
    "high": (ent(0x10000) + ent(0),
             res(A) + bytes(0x10000 - len(res(A))) + res(B), [(0, B), (1, A)]),
    "highest": (ent(0xFFFFF), bytes(0xFFFFF) + res(A), [(0, A)]),
    "novol": (ABSENT * 3 + ent(0), None,
              "g: picture 3: cannot read VOL.0: No such file or directory"),
    "volisdir": (ent(0), "dir", "g: picture 0: cannot read VOL.0: Is a directory"),
    "dirshort": (ent(0) + b"\x00\x08", VOL,
                 "g: PICDIR is 5 bytes, not a multiple of 3 (picture 1 is cut short)"),
    "dirlong": (ent(0) * 257, VOL, "g: PICDIR has 257 entries, more than 256"),
    "volume": (ent(0) + ent(8, vol=1), VOL,
               "g: picture 1: in VOL.1; only VOL.0 is supported"),
    "volumefirst": (ABSENT + ent(0, vol=15), VOL,
                    "g: picture 1: in VOL.15; only VOL.0 is supported"),
    "headvol": (ent(0), res(A, vol=2),
                "g: picture 0: the header at 0x0 names VOL.2, not VOL.0"),
    "signature": (ent(0) + ent(8), res(A) + res(B, sig=b"\x12\x35"),
                  "g: picture 1: no 12 34 signature at 0x8 (found 12 35)"),
    "headshort": (ent(0) + ent(8), VOL[:11],
                  "g: picture 1: the header at 0x8 is cut short (VOL.0 is 11 bytes)"),
    "pastend": (ent(0) + ent(64), VOL,
                "g: picture 1: the header at 0x40 is cut short (VOL.0 is 18 bytes)"),
    "payload": (ent(0) + ent(8), VOL[:-1],
                "g: picture 1: the 5-byte payload at 0xD runs past the end of VOL.0 (17 bytes)"),
    "size": (ent(0), res(A, size=4),
             "g: picture 0: the 4-byte payload at 0x5 runs past the end of VOL.0 (8 bytes)"),
}
for name, (picdir, vol, want) in cases.items():
    d = os.path.join(out, name, "g")
    os.makedirs(d)
    with open(os.path.join(d, "PICDIR"), "wb") as f:
        f.write(picdir)
    if vol == "dir":
        os.mkdir(os.path.join(d, "VOL.0"))
    elif vol is not None:
        with open(os.path.join(d, "VOL.0"), "wb") as f:
            f.write(vol)
    try:
        got = [(n, p) for _, n, p in qpri.extract(os.path.join(out, name), ("g",))]
    except (OSError, qpri.QpriError) as e:
        got = str(e)
    print(("ok %s" if got == want else "FAIL %s: got %r, expected %r")
          % ((name,) if got == want else (name, got, want)))
print("done %d" % len(cases))
PY
ext_rc=$?
ext_ok=0
ext_done=
while read -r ex_r ex_rest; do
    case $ex_r in
    ok) ok; ext_ok=$((ext_ok + 1)) ;;
    done) ext_done=$ex_rest ;;
    *) not_ok "extract: $ex_r $ex_rest" ;;
    esac
done < "$work/out"
if [ "$ext_rc" -eq 0 ] && [ "$ext_done" = "$ext_cases" ] &&
        [ "$ext_ok" -eq "$ext_cases" ]; then ok
else
    not_ok "extract: status $ext_rc, done '$ext_done', $ext_ok of $ext_cases cases passed"
    sed 's/^/    /' "$work/out"
fi

# a sparse game keeps its PICDIR numbers in the manifest, and a bad one
# stops scripts/qpri-manifest with the diagnostic
mkdir -p "$work/sparse/a" "$work/sparse/b"
cp "$work/ext/sparse/g/PICDIR" "$work/ext/sparse/g/VOL.0" "$work/sparse/a/"
cp "$work/ext/whole/g/PICDIR" "$work/ext/whole/g/VOL.0" "$work/sparse/b/"
cp "$work/base/README.md" "$work/sparse/"
rm -f "$work/base.manifest"
if qm_in sparse --write > "$work/out" 2>&1; then ok
else not_ok "sparse: write failed"; sed 's/^/    /' "$work/out"; fi
entry sparse "qpri0 [0-9a-f]* 5 a:1 b:1\$"
entry sparse "qpri1 [0-9a-f]* 3 a:3 b:0\$"
cp "$work/ext/volume/g/PICDIR" "$work/sparse/b/"
rejects badvolume sparse "b: picture 1: in VOL.1; only VOL.0 is supported"
cp "$work/first.manifest" "$work/base.manifest"

# the real fixtures match the committed manifest, which --write would
# not change
if python3 -I "$qm" > "$work/out" 2>&1; then ok
else not_ok "tests/expect/qpri/MANIFEST: rejected"; sed 's/^/    /' "$work/out"; fi
cp "$top/tests/expect/qpri/MANIFEST" "$work/real.manifest"
python3 -I "$qm" --manifest "$work/real.manifest" --write > /dev/null 2>&1
if cmp -s "$top/tests/expect/qpri/MANIFEST" "$work/real.manifest"; then ok
else not_ok "tests/expect/qpri/MANIFEST is not what --write makes"; fi

# make-fixtures builds the same qpri games each time, one per manifest
# entry, each holding its entry's payload
python3 -I "$top/scripts/make-fixtures" "$work/g1" > /dev/null 2>&1 &&
python3 -I "$top/scripts/make-fixtures" "$work/g2" > /dev/null 2>&1 ||
    not_ok "make-fixtures failed"
names=$(sed -n 's/^\(qpri[0-9]*\) .*/\1/p' "$top/tests/expect/qpri/MANIFEST")
built=$(cd "$work/g1" && ls -d qpri* | LC_ALL=C sort)
if [ "$built" = "$(echo "$names" | LC_ALL=C sort)" ]; then ok
else not_ok "make-fixtures built $built, the manifest lists $names"; fi
for n in $names; do
    if cmp -s "$work/g1/$n/VOL.0" "$work/g2/$n/VOL.0" &&
            cmp -s "$work/g1/$n/PICDIR" "$work/g2/$n/PICDIR"; then ok
    else not_ok "make-fixtures: $n differs between runs"; fi
    want=$(sed -n "s/^$n \([0-9a-f]*\) .*/\1/p" "$top/tests/expect/qpri/MANIFEST")
    got=$(python3 -I - "$top/scripts" "$work/g1" "$n" <<'PY'
import sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import qpri
print(" ".join(qpri.sha256(p) for _, _, p in qpri.extract(sys.argv[2], (sys.argv[3],))))
PY
)
    if [ "$got" = "$want" ]; then ok
    else not_ok "make-fixtures: $n holds $got, the manifest says $want"; fi
done

if [ -e "$top/scripts/__pycache__" ]; then
    not_ok "scripts/__pycache__ was written"
fi
echo "qpri: $pass passed, $fail failed"
[ "$fail" -eq 0 ]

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

# approved oracles are found by hash, and one whose payload has changed
# is not used: it is reported until it is reviewed again
printf 'oracle\n' > "$work/ok/$P.pri"
if [ "$(qm_in base --expect qpri0 pri 2>&1)" = "$work/ok/$P.pri" ]; then ok
else not_ok "expect: qpri0's approved oracle not found"; fi
if qm_in base --expect qpri1 pri > /dev/null 2>&1; then
    not_ok "expect: qpri1 has no approved oracle, but one was given"
else ok; fi
if qm_in changed --expect qpri0 pri > /dev/null 2>&1; then
    not_ok "expect: an oracle was given for a changed payload"
else ok; fi
qm_in changed --write > /dev/null 2>&1
rejects stale changed "approved $P.pri: no manifest entry has payload $P"
rm "$work/ok/$P.pri"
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

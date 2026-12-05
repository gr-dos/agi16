#!/bin/sh
#
# The logical dump reader (scripts/picmap.py, used by scripts/check-dump
# and scripts/check-fill) must accept a complete format-1 dump, with an
# unknown extension section, and reject each incomplete or ambiguous
# one. The dumps are built here, field by field, as src/debug.c writes
# them. Run by `make check`.

set -u

top=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/agi16-dumps.XXXXXX")
trap 'rm -rf "$work"' EXIT
pass=0
fail=0

# make NAME KIND: a dump of cycle 3 with v2 = 1 and f8 set, with KIND's
# fault
python3 -I - "$work" <<'PY'
import os, sys
out = sys.argv[1]

def sec(tag, data):
    return tag + len(data).to_bytes(4, "little") + data

vis = sec(b"VIS ", bytes(160 * 168))
pri = sec(b"PRI ", bytes(160 * 168))
vars_ = sec(b"VARS", bytes([0, 0, 1]) + bytes(253))
flag = sec(b"FLAG", bytes([0, 1]) + bytes(30))
head = b"AGI16DMP" + (1).to_bytes(2, "little") + (3).to_bytes(4, "little")
cases = {
    "good": head + vis + pri + vars_ + flag,
    "extension": head + vis + sec(b"XTRA", b"abc") + pri + vars_ + flag,
    "duplicate": head + vis + pri + vars_ + flag + sec(b"VARS", bytes(256)),
    "missing": head + vis + pri + flag,
    "short": head + vis + pri + vars_ + sec(b"FLAG", bytes(31)),
    "long": head + vis + sec(b"PRI ", bytes(160 * 168 + 1)) + vars_ + flag,
    "cut": head + vis + pri + vars_ + flag[:20],
    "magic": b"AGI16DMX" + head[8:] + vis + pri + vars_ + flag,
    "version": head[:8] + (2).to_bytes(2, "little") + head[10:] + vis + pri
               + vars_ + flag,
}
for name, data in cases.items():
    open(os.path.join(out, name + ".dmp"), "wb").write(data)
PY

check() {
    python3 -I "$top/scripts/check-dump" --state 3 2=1 8 "$work/$1.dmp" >/dev/null 2>&1
}

for good in good extension; do
    if check $good; then
        pass=$((pass + 1))
    else
        echo "FAIL: $good: rejected"
        fail=$((fail + 1))
    fi
done
for bad in duplicate missing short long cut magic version; do
    if check $bad; then
        echo "FAIL: $bad: accepted"
        fail=$((fail + 1))
    else
        pass=$((pass + 1))
    fi
done
# and the state check itself: a wrong variable, flag or cycle
for args in "4 2=1 8" "3 2=2 8" "3 2=1 9" "3 - 8" "3 2=1 -"; do
    set -- $args
    if python3 -I "$top/scripts/check-dump" --state "$1" "$2" "$3" "$work/good.dmp" >/dev/null 2>&1; then
        echo "FAIL: --state $args: accepted"
        fail=$((fail + 1))
    else
        pass=$((pass + 1))
    fi
done

echo "dumps: $pass passed, $fail failed"
[ "$fail" -eq 0 ]

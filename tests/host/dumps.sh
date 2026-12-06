#!/bin/sh
#
# The logical dump reader (scripts/picmap.py, used by scripts/check-dump
# and scripts/check-fill) must accept a complete format-1 dump, with an
# unknown extension section, and reject each incomplete or ambiguous
# one, and pick the record named from a file of several (PATH@CYCLE,
# PATH@CYCLE:K, PATH@CYCLE+). The dumps are built here, field by field, as src/debug.c writes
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
good = cases["good"]
head5 = head[:10] + (5).to_bytes(4, "little")
# several records: cycles 1, 3 and 5; cycle 3 twice, the second the
# last; and a good record followed by a cut-off one
cases["three"] = (head[:10] + (1).to_bytes(4, "little") + vis + pri
                  + sec(b"VARS", bytes(256)) + flag + good
                  + head5 + vis + pri + vars_ + flag)
cases["twice"] = good + good
cases["tail"] = good + head5 + vis
cases["twicefirst"] = good + head + vis + pri + sec(b"VARS", bytes(256)) + flag
for name, data in cases.items():
    open(os.path.join(out, name + ".dmp"), "wb").write(data)
PY

# check NAME[@CYCLE[+]]
check() {
    case $1 in
    *@*) f="$work/${1%%@*}.dmp@${1#*@}" ;;
    *)   f="$work/$1.dmp" ;;
    esac
    python3 -I "$top/scripts/check-dump" --state 3 2=1 8 "$f" >/dev/null 2>&1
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
# several records: one must be named, and found once (or, with +, as
# the last; @+ is the last whatever its cycle, here 5 for three)
for name in three@3 twice@3+ twice@3:1 twice@3:2 twicefirst@3:1 twice@+; do
    if check "$name"; then
        pass=$((pass + 1))
    else
        echo "FAIL: $name: rejected"
        fail=$((fail + 1))
    fi
done
for name in three three@5 three@4 twice twice@3 tail tail@3 twicefirst@3+ \
            three@x good@3+x twicefirst@3:2 twicefirst@3:3 three@3:0 three@+ three@++ \
            three@3:x three@3:1+ three@3: three@-1 three@ three@0x3 \
            three@3:01; do
    if check "$name"; then
        echo "FAIL: $name: accepted"
        fail=$((fail + 1))
    else
        pass=$((pass + 1))
    fi
done
# the second record of cycle 3 is the one with v2 = 0
if python3 -I "$top/scripts/check-dump" --expect "$work/twicefirst.dmp@3:2" v2=0 >/dev/null 2>&1; then
    pass=$((pass + 1))
else
    echo "FAIL: twicefirst@3:2 is not the second record"
    fail=$((fail + 1))
fi
if python3 -I "$top/scripts/check-dump" --records 1,3,5 "$work/three.dmp" >/dev/null 2>&1 &&
   ! python3 -I "$top/scripts/check-dump" --records 1,5 "$work/three.dmp" >/dev/null 2>&1; then
    pass=$((pass + 1))
else
    echo "FAIL: --records"
    fail=$((fail + 1))
fi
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

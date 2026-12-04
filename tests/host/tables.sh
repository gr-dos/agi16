#!/bin/sh
#
# Bad command tables must be rejected (scripts/agitables.py). Each case
# is a copy of docs/COVERAGE.md with one fault; scripts/gen-cmdtab and
# scripts/agi-opcodes must both fail on it, rather than read a command
# with the wrong arguments. Run by `make check`.

set -u

top=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/agi16-tables.XXXXXX")
trap 'rm -rf "$work"' EXIT
pass=0
fail=0

# case NAME SED-SCRIPT: the copy of COVERAGE.md that the script makes
# must be rejected by both tools
case_() {
    sed "$2" "$top/docs/COVERAGE.md" > "$work/$1.md"
    if cmp -s "$top/docs/COVERAGE.md" "$work/$1.md"; then
        echo "FAIL: $1: the edit changed nothing"
        fail=$((fail + 1))
        return
    fi
    if python3 -I "$top/scripts/gen-cmdtab" "$work/$1.md" >/dev/null 2>&1; then
        echo "FAIL: $1: gen-cmdtab accepted it"
        fail=$((fail + 1))
    else
        pass=$((pass + 1))
    fi
    if python3 -I "$top/scripts/agi-opcodes" --coverage "$work/$1.md" \
            "$top/tests/fixtures/hello" >/dev/null 2>&1; then
        echo "FAIL: $1: agi-opcodes accepted it"
        fail=$((fail + 1))
    else
        pass=$((pass + 1))
    fi
}

case_ letter     's/^| 3 | 03 | `assignn` | `vn` |/| 3 | 03 | `assignn` | `vx` |/'
case_ upper      's/^| 3 | 03 | `assignn` | `vn` |/| 3 | 03 | `assignn` | `VN` |/'
case_ unquoted   's/^| 3 | 03 | `assignn` | `vn` |/| 3 | 03 | `assignn` | vn |/'
case_ empty      's/^| 3 | 03 | `assignn` | `vn` |/| 3 | 03 | `assignn` |  |/'
case_ testletter 's/^| 1 | `equaln` | `vn` |/| 1 | `equaln` | `vq` |/'
case_ said       's/^| 14 | `said` | variable |/| 14 | `said` | `w` |/'
case_ duplicate  's/^| 4 | 04 |/| 3 | 04 |/'
case_ missing    '/^| 174 | AE |/d'
case_ testmiss   '/^| 18 | `right.posn` |/d'
case_ name       's/^| 3 | 03 | `assignn` |/| 3 | 03 | assignn |/'

# and the real table is accepted, with no bytecode left behind
if python3 -I "$top/scripts/gen-cmdtab" "$top/docs/COVERAGE.md" >/dev/null; then
    pass=$((pass + 1))
else
    echo "FAIL: gen-cmdtab rejected docs/COVERAGE.md"
    fail=$((fail + 1))
fi
if [ -e "$top/scripts/__pycache__" ]; then
    echo "FAIL: scripts/__pycache__ was written"
    fail=$((fail + 1))
else
    pass=$((pass + 1))
fi

echo "tables: $pass passed, $fail failed"
[ "$fail" -eq 0 ]

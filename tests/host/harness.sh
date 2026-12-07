#!/bin/sh
#
# The check helpers (tests/checks.sh) must report a batch that ended
# early: every step it never reached fails, by name, through not_ok,
# without stopping the run (set -u) or changing the caller's loop
# variables, and expect still reads its expected lines. Here a batch
# recorded step 1 in full and nothing after it. Run by `make check`.

set -u

top=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/agi16-harness.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work" || exit 2

pass=0
fail=0
. "$top/tests/checks.sh"

# step 1: complete, status 1, no output; steps 2 and 3: nothing
cat > S1A.TXT <<'EOS'
video mode: 3
int 08: F000:FEA5
int 09: F000:E987
int 1C: F000:FF53
int 23: 1234:0100
int 24: 1234:0200
pit reload: 65536
speaker: 0
free memory: 40000 paragraphs
EOS
cp S1A.TXT S1B.TXT
echo 'rc0 ' > R1A.TXT
echo 'rc0 ' > R1B.TXT
echo 'rc1 ' > R1.TXT
: > O1.TXT

# the helpers' own results, apart from this script's checks
log=$(
    seen=
    for s in 1 2 3; do
        rc $s 1
        expect $s < /dev/null
        seen="$seen $s"
    done
    f=kept
    for d in 2; do
        { expect $d; read -r line && echo "LEAK: $line"; } <<'EOS'
an expected line
EOS
    done
    expect < /dev/null
    echo "seen:$seen f=$f pass=$pass fail=$fail"
)
status=$?

hpass=0
hfail=0
want() {
    if printf '%s\n' "$log" | grep -qxF "$1"; then
        hpass=$((hpass + 1))
    else
        hfail=$((hfail + 1))
        echo "FAIL: no line: $1"
    fi
}
if [ $status = 0 ]; then
    hpass=$((hpass + 1))
else
    hfail=$((hfail + 1))
    echo "FAIL: the helpers stopped the shell (status $status)"
fi
want "FAIL: step 2: exit status missing, expected 1"
want "FAIL: step 2: state.exe exited with nothing recorded (R2A.TXT)"
want "FAIL: step 2: no output recorded (O2.TXT is missing)"
want "FAIL: step 3: exit status missing, expected 1"
want "FAIL: step 3: no output recorded (O3.TXT is missing)"
want "FAIL: harness: expect without a step"
# step 1 passes (status, state, output); steps 2 and 3 fail three
# times each, then step 2's expect again and the one without a step
want "seen: 1 2 3 f=kept pass=3 fail=8"
if printf '%s\n' "$log" | grep -q '^LEAK'; then
    hfail=$((hfail + 1))
    echo "FAIL: expect left its expected lines unread"
else
    hpass=$((hpass + 1))
fi
if [ $hfail != 0 ]; then
    printf '%s\n' "$log" | sed 's/^/    /'
fi
echo "harness: $hpass passed, $hfail failed"
[ $hfail = 0 ]

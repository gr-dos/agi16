#!/bin/sh
#
# Test agi16.exe under DOSBox-X.
#
# Each DOSBox-X run executes one batch file holding its DOS-side steps,
# and the results are checked on the host afterwards.  Each step N
# records agi16's exit status in RN.TXT and its standard output in
# ON.TXT.  DOS cannot redirect standard error, so diagnostics are not
# checked.  rc.bat uses goto rather than "if errorlevel N echo ... >file"
# because the DOSBox-X shell opens the redirection even when the test is
# false.
#
# Steps 1-19 run on DOSBox-X's default machine (SVGA, so EGA is
# present); steps 20-29 run with machine=cga, where agi16 must find no
# EGA; steps 30-39 run on the advertised minimum (docs/HARDWARE.md): an
# 8086 CPU (cputype=8086, which rejects later instructions) at roughly
# XT speed, 256 KB of conventional memory and DOSBox-X's DOS reporting
# version 2.11. That last one is only the reported version: a real
# DOS 2.x kernel is a manual test.
#
# To add a test: add a step to the batch file for its machine (command,
# then "call rc N") and the matching rc/expect/check lines below.
#
# Usage: tests/run.sh [path/to/agi16.exe]
# Environment: DOSBOX (default dosbox-x), KEEP=1 to keep the work
#              directory.

set -u

top=$(cd "$(dirname "$0")/.." && pwd)
exe=${1:-$top/agi16.exe}
DOSBOX=${DOSBOX:-dosbox-x}

command -v "$DOSBOX" >/dev/null || { echo "$DOSBOX not found" >&2; exit 2; }
[ -f "$exe" ] || { echo "$exe not found" >&2; exit 2; }

work=$(mktemp -d "${TMPDIR:-/tmp}/agi16.XXXXXX")
pass=0
fail=0
LC_ALL=C
export LC_ALL

# ------------------------------------------------------------------
# fixtures

cd "$work" || exit 2
cp "$exe" agi16.exe

cat > rc.bat <<'EOS'
@echo off
if errorlevel 2 goto rc2
if errorlevel 1 goto rc1
echo rc0 >c:\r%1.txt
goto end
:rc1
echo rc1 >c:\r%1.txt
goto end
:rc2
echo rc2 >c:\r%1.txt
:end
EOS

cat > ega.bat <<'EOS'
@echo off
rem --- help and version
agi16 --help >o1.txt
call rc 1
agi16 -h >o2.txt
call rc 2
agi16 --version >o3.txt
call rc 3
rem --- errors
agi16 --bogus >o4.txt
call rc 4
agi16 one two >o5.txt
call rc 5
rem --- adapter detection
agi16 --info >o6.txt
call rc 6
rem --- no interpreter yet
agi16 >o7.txt
call rc 7
EOS

cat > cga.bat <<'EOS'
@echo off
agi16 --info >o20.txt
call rc 20
agi16 >o21.txt
call rc 21
EOS

cat > min.bat <<'EOS'
@echo off
agi16 --info >o30.txt
call rc 30
agi16 --version >o31.txt
call rc 31
EOS

# dosbox MACHINE BATCH [-set SETTING]...
dosbox() {
    machine=$1
    batch=$2
    shift 2
    SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout 300 \
        "$DOSBOX" -defaultconf -silent -nogui -nomenu \
        -set "cpu cycles=max" -set "dosbox machine=$machine" "$@" \
        -c "mount c \"$work\"" -c "c:" \
        -c "$batch" -c "exit" >>dosbox.log 2>&1
}

dosbox svga_s3 ega.bat
dosbox cga cga.bat
dosbox ega min.bat -set "cpu cputype=8086" -set "cpu cycles=300" \
    -set "dosbox dos mem limit=256" -set "dos ver=2.11"

# ------------------------------------------------------------------
# checks

ok()     { pass=$((pass + 1)); }
not_ok() { echo "FAIL: $*"; fail=$((fail + 1)); }

# check NAME COMMAND...
check() {
    name=$1
    shift
    if "$@"; then ok; else not_ok "$name"; fi
}

# rc STEP EXPECTED-STATUS
rc() {
    got=$(tr -d ' \r' < "R$1.TXT" 2>/dev/null | sed 's/^rc//')
    if [ "$got" = "$2" ]; then
        ok
    else
        not_ok "step $1: exit status ${got:-missing}, expected $2"
    fi
}

# expect STEP < expected-lines; compares ON.TXT with CRs removed
expect() {
    tr -d '\r' < "O$1.TXT" 2>/dev/null > got.txt
    cat > want.txt
    if cmp -s got.txt want.txt; then
        ok
    else
        not_ok "step $1: output differs"
        diff want.txt got.txt | sed 's/^/    /'
    fi
}

# help and version
rc 1 0
check "step 1: help" grep -q '^Usage: agi16' O1.TXT
rc 2 0
check "step 2: -h same as --help" cmp -s O1.TXT O2.TXT
rc 3 0
expect 3 <<EOS
agi16 (agi16) $(cat "$top/VERSION")
EOS

# errors
rc 4 1
expect 4 < /dev/null
rc 5 1
expect 5 < /dev/null

# adapter detection: DOSBox-X starts in 80x25 colour text (mode 3)
rc 6 0
expect 6 <<'EOS'
memory: 640 KB
DOS: 5.00
video mode: 3
EGA: yes
EOS

# no interpreter yet
rc 7 1
expect 7 < /dev/null

# CGA: no EGA, so agi16 refuses to run
rc 20 0
expect 20 <<'EOS'
memory: 640 KB
DOS: 5.00
video mode: 3
EGA: no
EOS
rc 21 1
expect 21 < /dev/null

# the advertised minimum: 8086, 256 KB, DOS 2.11, EGA
rc 30 0
expect 30 <<'EOS'
memory: 256 KB
DOS: 2.11
video mode: 3
EGA: yes
EOS
rc 31 0
expect 31 <<EOS
agi16 (agi16) $(cat "$top/VERSION")
EOS

# ------------------------------------------------------------------

echo "$pass passed, $fail failed"
if [ "$fail" -ne 0 ] || [ "${KEEP:-0}" = 1 ]; then
    echo "work directory: $work"
else
    rm -rf "$work"
fi
[ "$fail" -eq 0 ]

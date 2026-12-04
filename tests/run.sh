#!/bin/sh
#
# Test agi16.exe under DOSBox-X.
#
# Each DOSBox-X run executes one batch file holding its DOS-side steps,
# and the results are checked on the host afterwards.  Each step N is
# "call run N ARGS...": run.bat records the machine state with
# tests/dos/state.exe in SNA.TXT, runs agi16 with ARGS, records its exit
# status in RN.TXT and its standard output in ON.TXT, then records the
# state again in SNB.TXT, which must be identical to SNA.TXT
# (docs/ARCHITECTURE.md, "Machine-state harness").  DOS cannot redirect
# standard error, so agi16's /errout puts diagnostics on standard output
# where they are checked.  rc.bat uses goto rather than "if errorlevel N echo ... >file"
# because the DOSBox-X shell opens the redirection even when the test is
# false.
#
# Steps 1-19 and 40-79 run on DOSBox-X's default machine (SVGA, so EGA
# is present); steps 20-29 run with machine=cga, where agi16 must find no
# EGA; steps 30-39 run on the advertised minimum (docs/HARDWARE.md): an
# 8086 CPU (cputype=8086, which rejects later instructions) at roughly
# XT speed, 256 KB of conventional memory and DOSBox-X's DOS reporting
# version 2.11. That last one is only the reported version: a real
# DOS 2.x kernel is a manual test.
#
# The fixture games are copied into the work directory (C:\HELLO and so
# on), with the hand-written games from scripts/make-fixtures (C:\WORDS,
# C:\BIG) and corrupted copies from scripts/make-malformed in C:\BAD.
#
# To add a test: add a "call run N ARGS..." step to the batch file for
# its machine and the matching rc/expect/check lines below. rc also
# compares the step's two state records.
#
# Usage: tests/run.sh [path/to/agi16.exe [path/to/state.exe]]
# Environment: DOSBOX (default dosbox-x), KEEP=1 to keep the work
#              directory.

set -u

top=$(cd "$(dirname "$0")/.." && pwd)
exe=${1:-$top/agi16.exe}
state=${2:-$top/build/state.exe}
DOSBOX=${DOSBOX:-dosbox-x}

command -v "$DOSBOX" >/dev/null || { echo "$DOSBOX not found" >&2; exit 2; }
[ -f "$exe" ] || { echo "$exe not found" >&2; exit 2; }
[ -f "$state" ] || { echo "$state not found (make build/state.exe)" >&2; exit 2; }

work=$(mktemp -d "${TMPDIR:-/tmp}/agi16.XXXXXX")
pass=0
fail=0
LC_ALL=C
export LC_ALL

# ------------------------------------------------------------------
# fixtures

cd "$work" || exit 2
cp "$exe" agi16.exe
cp "$state" state.exe
for game in hello room ego world; do
    cp -R "$top/tests/fixtures/$game" "$game"
done
python3 -I "$top/scripts/make-fixtures" . || exit 2
python3 -I "$top/scripts/make-malformed" bad "$top/tests/fixtures" . || exit 2

# The malformed cases, in step order from 50 (docs/ARCHITECTURE.md,
# "Malformed input"); each one's message is checked below.
malformed="nologdir dirlen novol diroff magic volbyte toobig trunc codelen
msgtab msgnul objname wordoff objtab wmid wnum wzero wpad wprefix wlong
wdigit"

cat > rc.bat <<'EOS'
@echo off
if errorlevel 4 goto rc4
if errorlevel 3 goto rc3
if errorlevel 2 goto rc2
if errorlevel 1 goto rc1
echo rc0 >c:\r%1.txt
goto end
:rc1
echo rc1 >c:\r%1.txt
goto end
:rc2
echo rc2 >c:\r%1.txt
goto end
:rc3
echo rc3 >c:\r%1.txt
goto end
:rc4
echo rc4 >c:\r%1.txt
:end
EOS

cat > run.bat <<'EOS'
@echo off
state >c:\s%1a.txt
agi16 %2 %3 %4 %5 %6 %7 %8 %9 >c:\o%1.txt
call rc %1
state >c:\s%1b.txt
EOS

cat > ega.bat <<'EOS'
@echo off
rem --- the harness itself: each change must show in its record
state >c:\x1a.txt
state /break:video
state >c:\x1b.txt
state /restore
state >c:\x2a.txt
state /break:pit
state >c:\x2b.txt
state /restore
state >c:\x3a.txt
state /break:speaker
state >c:\x3b.txt
state /restore
state >c:\x4a.txt
state /break:memory
state >c:\x4b.txt
state /restore
state >c:\x5a.txt
rem --- help and version
call run 1 --help
call run 2 -h
call run 3 --version
rem --- errors
call run 4 --bogus
call run 5 one two
rem --- adapter detection
call run 6 --info
rem --- a game loads, but the interpreter is not written yet
call run 7 hello
rem --- no game in the current directory
call run 8 /errout
rem --- critical errors (docs/HARDWARE.md): the handler under DOS 5.0,
rem --- and an injected error on the 3rd read (VIEWDIR) and the 8th
rem --- (logic 0's body, in VOL.0)
call run 9 /int24test
call run 10 /check /errout /fault:read:3 hello
call run 11 /check /errout /fault:read:8 hello
rem --- bad switches
call run 12 /bogus
call run 13 /fault:read:x
rem --- every resource of each fixture loads and checks
call run 40 /check hello
call run 41 /check room
call run 42 /check ego
call run 43 /check world
rem --- the hand-written games: a real dictionary, and a peak past 64 KiB
call run 44 /check words
call run 45 /check big
rem --- malformed input
EOS
step=50
for case in $malformed; do
    printf 'call run %d /check /errout bad\\%s\n' "$step" "$case" >> ega.bat
    step=$((step + 1))
done

cat > cga.bat <<'EOS'
@echo off
call run 20 --info
call run 21 
rem --- /check sets no video mode, so it runs without EGA
call run 22 /check hello
EOS

cat > min.bat <<'EOS'
@echo off
call run 30 --info
call run 31 --version
rem --- critical errors under DOS 2.11: Ignore, never Fail
call run 32 /int24test
call run 33 /check /errout /fault:read:8 hello
rem --- the largest fixture in 256 KB on an 8086
call run 34 /check world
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
# Checks the exit status, and that the machine state after the step is
# the same as before it.
rc() {
    got=$(tr -d ' \r' < "R$1.TXT" 2>/dev/null | sed 's/^rc//')
    if [ "$got" = "$2" ]; then
        ok
    else
        not_ok "step $1: exit status ${got:-missing}, expected $2"
    fi
    if [ ! -s "S$1A.TXT" ] || [ ! -s "S$1B.TXT" ]; then
        not_ok "step $1: no machine state record"
    elif cmp -s "S$1A.TXT" "S$1B.TXT"; then
        ok
    else
        not_ok "step $1: machine state changed"
        diff "S$1A.TXT" "S$1B.TXT" | sed 's/^/    /'
    fi
}

# baseline STEP: the state before STEP is the BIOS's own: text mode 3,
# the PIT at 18.2 Hz, the speaker off
baseline() {
    for want in 'video mode: 3' 'pit reload: 65536' 'speaker: 0'; do
        if tr -d '\r' < "S$1A.TXT" 2>/dev/null | grep -qx "$want"; then
            ok
        else
            not_ok "step $1: the state before it does not have '$want'"
        fi
    done
}

# breaks N FIELD: the harness noticed state /break: the records XNA and
# XNB differ in FIELD's line and nowhere else
breaks() {
    lines=$(diff "X$1A.TXT" "X$1B.TXT" | grep '^[<>]')
    if [ "$(printf '%s\n' "$lines" | grep -c "^[<>] $2: ")" = 2 ] &&
       [ "$(printf '%s\n' "$lines" | wc -l)" = 2 ]; then
        ok
    else
        not_ok "harness: state /break did not change only '$2'"
        printf '%s\n' "$lines" | sed 's/^/    /'
    fi
}

# the harness itself
breaks 1 'video mode'
breaks 2 'pit reload'
breaks 3 'speaker'
breaks 4 'free memory'
# and /restore undid them all
check "harness: /restore" cmp -s X1A.TXT X5A.TXT
baseline 1
baseline 20
baseline 30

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

# a game loads, but the interpreter is not written yet
rc 7 1
expect 7 < /dev/null
rc 8 2
expect 8 <<'EOS'
agi16: LOGDIR: not found (is this an AGI v2 game directory?)
EOS

# critical errors under DOS 5.0: Fail (3), the record filled, no DOS calls
rc 9 0
expect 9 <<'EOS'
action: 3
code: 2
drive: 1
pending: 1
DOS calls: 0
EOS
rc 10 2
expect 10 <<'EOS'
agi16: hello\VIEWDIR: read fault (critical error 0x0B) while reading
EOS
rc 11 2
expect 11 <<'EOS'
agi16: hello\VOL.0: read fault (critical error 0x0B) while reading
EOS

# bad switches
rc 12 1
expect 12 < /dev/null
rc 13 1
expect 13 < /dev/null

# /check: the sizes are the VOL headers' lengths, as scripts/agi-opcodes
# reads them; the heap peak is the four directory files, OBJECT,
# WORDS.TOK and the largest resource
rc 40 0
expect 40 <<'EOS'
logic 0: 34 bytes
logic 1: 32 bytes
objects: 1, animated: 16
words: 0
heap peak: 101 bytes
EOS
rc 41 0
expect 41 <<'EOS'
logic 0: 34 bytes
logic 1: 123 bytes
picture 0: 257 bytes
objects: 1, animated: 16
words: 0
heap peak: 327 bytes
EOS
rc 42 0
expect 42 <<'EOS'
logic 0: 36 bytes
logic 1: 142 bytes
picture 0: 364 bytes
view 0: 591 bytes
objects: 1, animated: 16
words: 0
heap peak: 664 bytes
EOS
world_check() {
    cat <<'EOS'
logic 0: 36 bytes
logic 1: 151 bytes
logic 2: 161 bytes
picture 0: 364 bytes
picture 1: 240 bytes
view 0: 591 bytes
objects: 1, animated: 16
words: 0
heap peak: 670 bytes
EOS
}
rc 43 0
expect 43 <<EOS
$(world_check)
EOS
rc 44 0
expect 44 <<'EOS'
logic 0: 6 bytes
objects: 1, animated: 16
words: 7
heap peak: 119 bytes
EOS
# 3 (LOGDIR) + 8 (OBJECT) + 53 (WORDS.TOK) + 65,530 (logic 0)
rc 45 0
expect 45 <<'EOS'
logic 0: 65530 bytes
objects: 1, animated: 16
words: 0
heap peak: 65594 bytes
EOS

# malformed input: status 2, and the message naming the problem. The
# resources before the bad one are listed first.
malformed_expect() {
    case $1 in
    nologdir) printf '%s\n' 'agi16: bad\nologdir\LOGDIR: not found (is this an AGI v2 game directory?)' ;;
    dirlen)   printf '%s\n' 'agi16: bad\dirlen\LOGDIR: length 5 is not a multiple of 3' ;;
    novol)    printf '%s\n' 'agi16: bad\novol\VOL.0: not found, but a directory file names it' ;;
    diroff)   printf '%s\n' 'logic 0: 34 bytes'
              printf '%s\n' 'agi16: logic 1: bad\diroff\VOL.0 offset 4096 is past the end of the file' ;;
    magic)    printf '%s\n' 'logic 0: 34 bytes'
              printf '%s\n' 'agi16: logic 1: no resource header at bad\magic\VOL.0 offset 39' ;;
    volbyte)  printf '%s\n' 'logic 0: 34 bytes'
              printf '%s\n' 'agi16: logic 1: no resource header at bad\volbyte\VOL.0 offset 39' ;;
    toobig)   printf '%s\n' 'logic 0: 34 bytes'
              printf '%s\n' 'agi16: logic 1: 65531 bytes, larger than 65530' ;;
    trunc)    head -5 <<'EOS'
logic 0: 36 bytes
logic 1: 151 bytes
logic 2: 161 bytes
picture 0: 364 bytes
picture 1: 240 bytes
EOS
              printf '%s\n' 'agi16: view 0: 591 bytes at bad\trunc\VOL.0 offset 977 run past the end of the file' ;;
    codelen)  printf '%s\n' 'logic 0: 34 bytes'
              printf '%s\n' 'agi16: logic 1: the bytecode length is not within the resource' ;;
    msgtab)   printf '%s\n' 'logic 0: 34 bytes'
              printf '%s\n' 'agi16: logic 1: the message table is not within the resource' ;;
    msgnul)   printf '%s\n' 'logic 0: 34 bytes'
              printf '%s\n' 'agi16: logic 1: message 1 is not within the message text, or not terminated' ;;
    objname)  printf '%s\n' 'agi16: bad\objname\OBJECT: item 0: the name is not within the file' ;;
    objtab)   printf '%s\n' 'agi16: bad\objtab\OBJECT: item 0: the name is not within the file' ;;
    wmid)     printf '%s\n' 'agi16: bad\wmid\WORDS.TOK: word 2 is not where its letter'"'"'s offset points' ;;
    wnum)     printf '%s\n' 'agi16: bad\wnum\WORDS.TOK: word 5 is not where its letter'"'"'s offset points' ;;
    wzero)    printf '%s\n' 'agi16: bad\wzero\WORDS.TOK: the offset of letter 25 is not the start of a word of that letter' ;;
    wpad)     printf '%s\n' 'agi16: bad\wpad\WORDS.TOK: the offset of letter 25 is not the start of a word of that letter' ;;
    wprefix)  printf '%s\n' 'agi16: bad\wprefix\WORDS.TOK: word 1 shares more characters than the word before' ;;
    wlong)    printf '%s\n' 'agi16: bad\wlong\WORDS.TOK: word 0 is longer than 64 characters' ;;
    wdigit)   printf '%s\n' 'agi16: bad\wdigit\WORDS.TOK: word 1 does not start with a letter' ;;
    wordoff)  printf '%s\n' 'agi16: bad\wordoff\WORDS.TOK: the offset of letter 0 is not within the file' ;;
    esac
}
step=50
for case in $malformed; do
    rc $step 2
    expect $step <<EOS
$(malformed_expect "$case")
EOS
    step=$((step + 1))
done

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
rc 22 0
expect 22 <<'EOS'
logic 0: 34 bytes
logic 1: 32 bytes
objects: 1, animated: 16
words: 0
heap peak: 101 bytes
EOS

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
# DOS 2.x has no Fail: the handler answers Ignore (0), and the injected
# error still ends in a data error
rc 32 0
expect 32 <<'EOS'
action: 0
code: 2
drive: 1
pending: 1
DOS calls: 0
EOS
rc 33 2
expect 33 <<'EOS'
agi16: hello\VOL.0: read fault (critical error 0x0B) while reading
EOS
rc 34 0
expect 34 <<EOS
$(world_check)
EOS

# ------------------------------------------------------------------

echo "$pass passed, $fail failed"
if [ "$fail" -ne 0 ] || [ "${KEEP:-0}" = 1 ]; then
    echo "work directory: $work"
else
    rm -rf "$work"
fi
[ "$fail" -eq 0 ]

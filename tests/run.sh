#!/bin/sh
#
# Test agi16.exe under DOSBox-X.
#
# Each DOSBox-X run executes one batch file holding its DOS-side steps,
# and the results are checked on the host afterwards.  Each step N is
# "call run N ARGS...": run.bat records the machine state with
# tests/dos/state.exe in SNA.TXT (its exit status in RNA.TXT), runs agi16
# with ARGS, records its exit status in RN.TXT and its standard output in
# ON.TXT, then records the state again in SNB.TXT (RNB.TXT). Both records
# must be complete and valid, and identical (docs/ARCHITECTURE.md,
# "Machine-state harness").  DOS cannot redirect
# standard error, so agi16's /errout puts diagnostics on standard output
# where they are checked.  rc.bat uses goto rather than "if errorlevel N echo ... >file"
# because the DOSBox-X shell opens the redirection even when the test is
# false.
#
# Steps 1-19 and 40-99 run on DOSBox-X's default machine (SVGA, so EGA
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
wdigit lunkact lunktest largs lskip lmid lback lor lnot lsaid"
# (steps 50-79 are full; lbigsaid is step 86, after the run failures)

# Logics that pass the load-time scan but fail when run, in step order
# from 80.
runfail="rdeep rmsg rnoimp rnolog robj rhas"
# and more from 258
runfail2="rpicdir rviewdir rsnddir rctl rpicff"

# Views that fail the load-time check, from step 150, and object games
# that fail when run, from 170.
badviews="vshort vnoloop vlooptab vloopoff vnocel vceltab vceloff vwidth0
vwidth vheight0 vheight vmirror vrowend vwide vloophdr vcelhdr"
objfail="rnoview rdrawnov rdir rnowhere"

# Bad key scripts (/keys), from step 186: each NAME's script is in
# KB<n>.TXT (kmissing has none), and its message is checked below.
badkeys="kmissing korder kzero kaction kname krange knonum kextra knodump knogfx knoaction klines knul kcr kneg kplus kover khex"

# ENTER2.TXT: Enter for the message window each Questive game opens in
# cycle 2 (its room description, or hello's greeting)
printf '2 reply enter\n' > ENTER2.TXT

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
call rc %1a
agi16 %2 %3 %4 %5 %6 %7 %8 %9 >c:\o%1.txt
call rc %1
state >c:\s%1b.txt
call rc %1b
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
rem --- a failed PIT measurement, twice: identical, but never valid
state /ticks:0 >c:\x6a.txt
call rc x6a
state /ticks:0 >c:\x6b.txt
call rc x6b
rem --- help and version
call run 1 --help
call run 2 -h
call run 3 --version
rem --- errors
call run 4 --bogus
call run 5 one two
rem --- adapter detection
call run 6 --info
rem --- a game runs in mode 0Dh (nothing is drawn yet), and is captured
call run 7 /cycles:3 /capture:H.CAP /keys:ENTER2.TXT hello
rem --- no game in the current directory
call run 8 /errout
rem --- critical errors (docs/HARDWARE.md): the handler under DOS 5.0,
rem --- and an injected error on the 3rd read (VIEWDIR) and the 8th
rem --- (logic 0's body, in VOL.0)
call run 9 /int24test
rem --- the answers DOS 3+ allows: Ignore only; Retry only, and none but
rem --- Abort, where the handler restores the machine before aborting
call run 88 /int24test:20
call run 89 /int24test:10
call run 90 /int24test:00
call run 15 /int24test:xyz
rem --- installing and restoring the timer twice; atexit failing
call run 91 /timertest
call run 92 /nogfx /errout /fault:atexit world
call run 10 /check /errout /fault:read:3 hello
call run 11 /check /errout /fault:read:8 hello
rem --- bad switches
call run 12 /bogus
call run 13 /fault:read:x
call run 14 /nogfx /cycles:0
rem --- every resource of each fixture loads and checks
call run 40 /check hello
call run 41 /check room
call run 42 /check ego
call run 43 /check world
rem --- the hand-written games: a real dictionary, and a peak past 64 KiB
call run 44 /check words
call run 45 /check big
rem --- the logic interpreter without video, traced
call run 46 /nogfx /cycles:2 /trace /keys:ENTER2.TXT hello
call run 47 /nogfx /cycles:3 /trace /keys:ENTER2.TXT world
call run 48 /nogfx /cycles:1 /trace control
rem --- the 60 Hz timer: 31 cycles at v10 = 2, then back to back
call run 49 /nogfx /cycles:31 /stats /keys:ENTER2.TXT world
call run 87 /nogfx /cycles:31 /stats /fast /keys:ENTER2.TXT world
rem --- video: the test screens, timing with video, a data error in mode 0Dh
call run 16 /gfxtest:G
call run 17 /cycles:3 /stats /keys:ENTER2.TXT world
call run 19 /gfxtest:TOOLONG
rem --- the capture failing, with the timer and mode 0Dh in: a path that
rem --- cannot be created, a critical error on a write, a full disk, and
rem --- the close failing
call run 24 /cycles:2 /errout /capture:NODIR\X.CAP /keys:ENTER2.TXT world
call run 25 /cycles:2 /errout /capture:W.CAP /fault:write:3 /keys:ENTER2.TXT world
call run 26 /cycles:2 /errout /capture:W.CAP /fault:full:1 /keys:ENTER2.TXT world
call run 27 /cycles:2 /errout /capture:W.CAP /fault:close:1 /keys:ENTER2.TXT world
rem --- the exit safeguard failing on the video-only path
call run 94 /errout /fault:atexit /gfxtest:F
rem --- pictures against hand-authored maps: dumped without video, then
rem --- captured and dumped with it; the fill's stack running out
call run 95 /nogfx /cycles:1 /dump:PL.DMP plines
call run 96 /nogfx /cycles:1 /dump:PF.DMP pfill
call run 97 /nogfx /cycles:1 /dump:PP.DMP ppens
call run 98 /cycles:1 /capture:PLV.CAP /dump:PLV.DMP plines
call run 99 /cycles:1 /capture:PFV.CAP pfill
call run 100 /cycles:1 /capture:PPV.CAP ppens
call run 101 /nogfx /cycles:1 /errout /fault:spans:1 pfill
call run 102 /check /errout bad\pnoend
call run 103 /check /errout bad\punk
call run 104 /check /errout bad\parg
call run 105 /check /errout bad\pstray
rem --- the Questive pictures, with video
call run 106 /cycles:3 /capture:RM.CAP /stats /keys:ENTER2.TXT room
rem --- incomplete coordinate groups, one of each kind
call run 111 /check /errout bad\pcorny
call run 112 /check /errout bad\pcornx
call run 113 /check /errout bad\prel
call run 114 /check /errout bad\pabs
call run 115 /check /errout bad\pfillodd
call run 116 /check /errout bad\pplot
call run 117 /check /errout bad\psplat
rem --- draw.pic changes the buffer; only show.pic changes the screen
call run 118 /cycles:1 /capture:NS.CAP /dump:NS.DMP pnoshow
call run 119 /cycles:1 /capture:SH.CAP /dump:SH.DMP pshow
rem --- fills against an independent pixel-by-pixel search
call run 120 /nogfx /cycles:1 /dump:F0.DMP frooms
call run 121 /nogfx /cycles:1 /dump:F1.DMP fcomb
call run 122 /nogfx /cycles:1 /dump:F2.DMP fisland
call run 123 /nogfx /cycles:1 /dump:F3.DMP fsnake
call run 124 /nogfx /cycles:1 /dump:F4.DMP fscreen
call run 125 /nogfx /cycles:1 /dump:F5.DMP fapart
call run 127 /nogfx /cycles:1 /dump:F7.DMP fturn
rem --- the dump's variables, flags and cycle
call run 126 /nogfx /cycles:3 /dump:ST.DMP state
rem --- objects (OBJ_GAMES), moved by v6
call run 130 /nogfx /cycles:40 /dump:O0.DMP oright
call run 131 /cycles:25 /capture:O1.CAP /dump:O1.DMP oleft
call run 132 /nogfx /cycles:30 /dump:O2.DMP oup
call run 133 /nogfx /cycles:20 /dump:O3.DMP odown
call run 134 /nogfx /cycles:1 /dump:O4.DMP oplace
call run 135 /nogfx /cycles:8 /dump:O5.DMP ocontrol
call run 136 /nogfx /cycles:40 /dump:O6.DMP ocontrol
call run 137 /nogfx /cycles:2 /dump:O7.DMP opri
call run 138 /nogfx /cycles:50 /dump:O8.DMP ocontact
call run 139 /nogfx /cycles:12 /dump:O9.DMP oroom
call run 140 /cycles:8 /capture:ON.CAP /dump:ON.DMP onoshow
call run 141 /cycles:3 /capture:EG.CAP /dump:EG.DMP /keys:ENTER2.TXT ego
call run 142 /nogfx /cycles:2 /dump:OH.DMP ohide
call run 145 /nogfx /cycles:1 /dump:OF.DMP ofar
call run 146 /nogfx /cycles:14 /dump:OL1.DMP olayers
call run 147 /cycles:21 /capture:OL2.CAP /dump:OL2.DMP olayers
call run 148 /cycles:1 /capture:ON2.CAP /dump:ON2.DMP onoshow2
call run 166 /nogfx /cycles:4 /stats obig
call run 167 /nogfx /cycles:4 /stats osmall
rem --- input: key scripts, and real keys typed by AUTOTYPE
call run 180 /nogfx /fast /cycles:40 /keys:K1.TXT /dump:K1.DMP ego
call run 181 /fast /cycles:12 /keys:K2.TXT /dump:K2.DMP /capture:K2E.CAP ego
call run 182 /nogfx /fast /cycles:10 /keys:K3.TXT /dump:K3.DMP ikeys
call run 183 /nogfx /fast /cycles:50 /keys:K4.TXT /dump:K4.DMP ikeys
call run 184 /fast /cycles:50 /errout /keys:K5.TXT ego
autotype -w 1 -p 0.5 right q q q
call run 185 /nogfx /cycles:400 /dump:K6.DMP ikeys
rem --- malformed input
EOS
# The key scripts. K1: Questive's ego walks right from (80,140) for 8
# cycles, stops, walks up for 7, and Alt-Z (set.key's controller 1 in
# its logic 0) asks to quit (quit(0)), answered Enter; with CRLF, a
# comment and a blank line. Enter closes its room description first.
printf '# the ego walk\r\n2 reply enter\r\n2 dump\r\n3 key right\r\n10 dump\r\n\r\n11 key right   # again: stop\r\n13 dump\r\n14 key up\r\n20 dump\r\n21 key 0 44\r\n21 reply enter\r\n' > K1.TXT
# K2: a dump and a capture of the same cycle, the capture named
printf '2 reply enter\n3 key right\n10 capture K2.CAP\n10 dump\n' > K2.TXT
# K3: ikeys' controllers, v19, and the direction keys
cat > K3.TXT <<'EOS'
3 key 0 59
3 key esc
3 key 97 30
3 dump
4 key 98 48
4 dump
5 key right
5 key right
5 dump
6 key home
6 dump
7 key home
7 dump
8 key pgdn
9 key stop
9 dump
EOS
# K4: q quits in cycle 6; K5: Ctrl-Break in cycle 4
printf '6 key 113 16\n' > K4.TXT
printf '2 reply enter\n4 key break\n' > K5.TXT
step=186
for case in $badkeys; do
    case $case in
    korder)    printf '5 dump\n3 dump\n' ;;
    kzero)     printf '0 key up\n' ;;
    kaction)   printf '3 jump\n' ;;
    kname)     printf '3 key shift\n' ;;
    krange)    printf '3 key 256 0\n' ;;
    knonum)    printf '3 key 97\n' ;;
    kextra)    printf '3 dump now\n' ;;
    knodump)   printf '3 dump\n' ;;
    knogfx)    printf '3 capture X.CAP\n' ;;
    knoaction) printf '3\n' ;;
    klines)    awk 'BEGIN { for (i = 0; i < 4096; i++) print "" }' ;;
    knul)      printf '3 dump\000 jump\n' ;;
    kcr)       printf '3 dump\r jump\n' ;;
    kneg)      printf '3 key -1 0\n' ;;
    kplus)     printf '3 key +1 0\n' ;;
    kover)     printf '4294967296 dump\n' ;;
    khex)      printf '3 key 0x 0\n' ;;
    esac > "KB$step.TXT"
    [ "$case" = kmissing ] && rm -f "KB$step.TXT"
    if [ "$case" = knodump ]; then
        printf 'call run %d /nogfx /cycles:2 /errout /keys:KB%d.TXT ikeys\n' "$step" "$step" >> ega.bat
    else
        printf 'call run %d /nogfx /cycles:2 /errout /keys:KB%d.TXT /dump:KB.DMP ikeys\n' "$step" "$step" >> ega.bat
    fi
    step=$((step + 1))
done
# 204: a capture created and closed while the dump file is open; the
# second close (the dump's, at the end) fails
printf '1 dump\n2 reply enter\n2 capture KF.CAP\n' > KF.TXT
# 205: numbers: leading zeros are decimal, hex either case, the largest
# cycle; the last line has no LF
printf '3 key 010 0x1e\n3 dump\n4 key 0x61 0X1E\n4 dump\n4294967295 dump' > KG.TXT
# 206: quit, then a dump and a named capture, in one cycle
printf '6 key 113 16\n6 dump\n6 capture KQ.CAP\n' > KQ.TXT
cat >> ega.bat <<'EOS'
call run 204 /cycles:3 /errout /keys:KF.TXT /dump:KF.DMP /fault:close:2 ego
call run 205 /nogfx /fast /cycles:5 /keys:KG.TXT /dump:KG.DMP ikeys
call run 206 /fast /cycles:50 /keys:KQ.TXT /dump:KQ.DMP /capture:KQE.CAP ikeys
call run 207 /nogfx /cycles:-1 hello
call run 208 /nogfx /cycles:4294967296 hello
call run 209 /nogfx /cycles:+5 hello
call run 210 /nogfx /fault:read:-1 /cycles:2 hello
rem --- text windows
call run 211 /cycles:5 /keys:KH.TXT /capture:HE.CAP /dump:HE.DMP hello
call run 212 /cycles:5 /keys:KR.TXT /capture:RE.CAP /dump:RE.DMP room
call run 213 /cycles:14 /keys:KT.TXT /capture:TME.CAP /dump:TM.DMP tmsg
call run 214 /nogfx /cycles:3 /errout /keys:KN.TXT tmsg
call run 215 /cycles:20 /keys:KQP.TXT /dump:TQ.DMP tquit
call run 216 /fast /cycles:76 /keys:KW.TXT /capture:TWE.CAP /dump:TW.DMP twindow
call run 217 /fast /cycles:9 /keys:KV.TXT /capture:TVE.CAP /dump:TV.DMP tvis
call run 218 /nogfx /cycles:20 /keys:KQ2.TXT /dump:TQ2.DMP tquit2
call run 219 /nogfx /cycles:3 /errout /keys:KU.TXT hello
rem --- sound
call run 221 /sndtest
call run 222 /nogfx /cycles:40 /keys:KS1.TXT /dump:SS.DMP ssnd
call run 223 /nogfx /cycles:40 /keys:KS2.TXT /dump:SR.DMP srep
call run 224 /nogfx /cycles:40 /keys:KS2.TXT /dump:SR2.DMP srep2
call run 225 /nogfx /cycles:30 /keys:KS3.TXT /dump:SST.DMP sstop
call run 226 /nogfx /cycles:30 /keys:KS3.TXT /dump:SM.DMP sroom
call run 227 /nogfx /cycles:7 /keys:KS4.TXT /dump:SF.DMP sf9
call run 228 /nogfx /cycles:10 /dump:SQ.DMP squit
call run 229 /cycles:10 /errout serr
call run 230 /cycles:10 /errout /keys:KS5.TXT squit
call run 231 /cycles:3 /dump:SC.DMP squit
call run 232 /nogfx /cycles:3 /errout snl
call run 233 /nogfx /cycles:2 /errout sbad1
call run 234 /nogfx /cycles:2 /errout sbad2
call run 235 /check /errout sbad3
call run 236 /check /errout sbad4
call run 239 /check ssnd
call run 241 /nogfx /cycles:5 /keys:KS6.TXT /dump:TX.DMP stext
call run 242 /nogfx /cycles:7 /keys:KS7.TXT /dump:SA.DMP ssnd
rem --- a speaker on before agi16, which never plays a sound, stays on
state /break:speaker
call run 240 /nogfx /cycles:10 /dump:SO.DMP sown
state /restore
rem --- control lines; priority screens
call run 245 /nogfx /cycles:1 /dump:PC.DMP pctrl
call run 246 /cycles:1 /capture:PCV.CAP pctrl
call run 247 /cycles:1 /keys:KPL.TXT /capture:PRLE.CAP prlines
call run 248 /cycles:1 /keys:KPF.TXT /capture:PRFE.CAP prfill
call run 249 /cycles:1 /keys:KPP.TXT /capture:PRPE.CAP prpens
call run 250 /cycles:1 /keys:KPC.TXT /capture:PRCE.CAP prctrl
call run 251 /nogfx /cycles:1 /dump:PRV.DMP prctrl
call run 252 /cycles:1 /errout /keys:KPN.TXT /dump:PRX.DMP prctrl
call run 253 /cycles:1 /errout /keys:KPB.TXT prctrl
call run 254 /cycles:1 /keys:KG0.TXT /dump:QP0.DMP qpri0
call run 255 /cycles:1 /keys:KG1.TXT /dump:QP1.DMP qpri1
call run 256 /cycles:1 /keys:KG2.TXT /dump:QP2.DMP qpri2
EOS
# The text scripts: a capture of each window while it waits, then its
# reply. KT's first reply ("a") is ignored, and the dump and capture
# before the next are done with the window still open.
printf '2 capture HW.CAP\n2 reply enter\n' > KH.TXT
printf '2 capture RW.CAP\n2 reply enter\n' > KR.TXT
cat > KT.TXT <<'EOS'
2 reply 97 30
2 dump
2 capture T2.CAP
2 reply enter
3 capture T3.CAP
3 reply esc
4 capture T4.CAP
4 reply enter
5 capture T5.CAP
5 reply enter
6 capture T6.CAP
6 reply enter
7 dump
8 capture T8.CAP
8 reply enter
9 capture T9.CAP
9 reply enter
10 capture T10.CAP
10 reply enter
11 capture T11.CAP
11 reply enter
12 capture T12.CAP
12 reply enter
13 capture T13.CAP
13 reply enter
EOS
printf '2 key esc\n' > KN.TXT
printf '3 capture QP.CAP\n3 reply esc\n4 dump\n5 reply enter\n' > KQP.TXT
printf '70 capture TW.CAP\n70 dump\n75 reply enter\n' > KW.TXT
cat > KV.TXT <<'EOS'
1 dump
2 capture V2.CAP
2 reply enter
2 dump
2 capture V2E.CAP
3 capture V3.CAP
4 reply enter
4 capture V4E.CAP
5 dump
5 capture V5.CAP
8 reply enter
8 capture V8E.CAP
8 dump
EOS
printf '3 reply esc\n4 dump\n5 reply esc\n6 dump\n7 reply enter\n' > KQ2.TXT
printf '1 reply enter\n2 reply enter\n' > KU.TXT
# The priority screen scripts: show.pri.screen waits in cycle 1; its
# screen is captured, then any key ends it. KPN has no reply for it,
# KPB gives Ctrl-Break.
for kp in L F P C M; do
    printf '1 capture PR%s.CAP\n1 reply 32 57\n' $kp > KP$kp.TXT
done
printf '1 dump\n' > KPN.TXT
printf '1 reply break\n' > KPB.TXT
for kq in 0 1 2; do
    printf '1 capture QP%s.CAP\n1 reply 97 30\n1 dump\n' $kq > KG$kq.TXT
done
printf '2 reply enter\n3 reply enter\n' > KL.TXT
# The sound scripts. Each first dumps in cycle 1, before a sound starts:
# creating the dump file can take tens of ticks, while notes go on.
printf '1 dump\n5 dump\n12 dump\n19 dump\n' > KS1.TXT
printf '1 dump\n3 dump\n4 dump\n' > KS2.TXT
printf '1 dump\n3 dump\n4 dump\n5 dump\n30 dump\n' > KS3.TXT
printf '1 dump\n2 dump\n4 dump\n5 dump\n6 dump\n' > KS4.TXT
printf '3 key break\n' > KS5.TXT
printf '1 dump\n3 dump\n4 dump\n' > KS6.TXT
printf '6 dump\n' > KS7.TXT
step=50
for case in $malformed; do
    printf 'call run %d /check /errout bad\\%s\n' "$step" "$case" >> ega.bat
    step=$((step + 1))
done
step=80
for case in $runfail; do
    printf 'call run %d /nogfx /cycles:2 /errout bad\\%s\n' "$step" "$case" >> ega.bat
    step=$((step + 1))
done
printf 'call run 86 /check /errout bad\\lbigsaid\n' >> ega.bat
step=258
for case in $runfail2; do
    printf 'call run %d /nogfx /cycles:2 /errout bad\\%s\n' "$step" "$case" >> ega.bat
    step=$((step + 1))
done
step=150
for case in $badviews; do
    printf 'call run %d /check /errout bad\\%s\n' "$step" "$case" >> ega.bat
    step=$((step + 1))
done
step=170
for case in $objfail; do
    printf 'call run %d /nogfx /cycles:2 /errout bad\\%s\n' "$step" "$case" >> ega.bat
    step=$((step + 1))
done
printf 'call run 18 /cycles:2 /errout bad\\robj\n' >> ega.bat

cat > cga.bat <<'EOS'
@echo off
call run 20 --info
call run 21 
rem --- /check sets no video mode, so it runs without EGA
call run 22 /check hello
rem --- the video test needs EGA too
call run 23 /gfxtest:C
EOS

cat > min.bat <<'EOS'
@echo off
call run 30 --info
call run 31 --version
rem --- critical errors under DOS 2.11: Ignore, never Fail
call run 32 /int24test
call run 37 /int24test:00
call run 38 /timertest
call run 33 /check /errout /fault:read:8 hello
rem --- the largest fixture in 256 KB on an 8086
call run 34 /check world
call run 35 /nogfx /cycles:3 /keys:ENTER2.TXT world
rem --- mode 0Dh on an EGA 8086
call run 39 /gfxtest:M
call run 28 /cycles:3 /capture:M.CAP /keys:ENTER2.TXT hello
call run 29 /cycles:2 /errout /capture:W2.CAP /fault:write:3 /keys:ENTER2.TXT world
call run 93 /cycles:31 /stats pace
rem --- pictures on the EGA 8086
call run 107 /cycles:1 /capture:MPF.CAP pfill
call run 108 /nogfx /cycles:1 /dump:MPP.DMP ppens
rem --- how long world's picture takes to draw, and to show, at XT speed
call run 109 /nogfx /cycles:2 /fast /stats /keys:ENTER2.TXT world
call run 110 /cycles:2 /fast /stats /keys:ENTER2.TXT world
call run 36 /nogfx /cycles:31 /stats pace
rem --- objects on the EGA 8086
call run 143 /nogfx /cycles:40 /dump:MO.DMP oright
call run 144 /cycles:25 /capture:MO1.CAP oleft
rem --- a message referring to itself, on the 8086
call run 220 /nogfx /cycles:4 /stats /keys:KL.TXT tloop
rem --- sound on the 8086
call run 237 /sndtest
call run 238 /cycles:40 /dump:MS.DMP ssnd
call run 243 /cycles:5 /keys:KS6.TXT /dump:MX.DMP stext
call run 244 /nogfx /cycles:7 /keys:KS7.TXT /dump:MA.DMP ssnd
rem --- a priority screen on the 8086
call run 257 /cycles:1 /keys:KPM.TXT /capture:PRME.CAP prctrl
EOS

# dosbox MACHINE BATCH [-set SETTING]...
# A batch that hangs is stopped after 300 seconds; DOSBox-X can ignore
# the TERM signal, so KILL follows 10 seconds later (the steps not run
# then fail as missing).
dosbox() {
    machine=$1
    batch=$2
    shift 2
    SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy timeout -k 10 300 \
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
note()   { echo "note: $*"; }
not_ok() { echo "FAIL: $*"; fail=$((fail + 1)); }

# check NAME COMMAND...
check() {
    name=$1
    shift
    if "$@"; then ok; else not_ok "$name"; fi
}

# status FILE: the exit status rc.bat recorded in FILE, or nothing
status() {
    tr -d ' \r' 2>/dev/null < "$1" | sed 's/^rc//'
}

# record_ok FILE: succeeds if FILE is a complete state record: exactly
# the nine lines state.exe prints, in order, each in its format, with a
# measured PIT reload (a multiple of 1,024 from 1,024 to 65,536, never
# "failed"). Otherwise prints why.
record_ok() {
    tr -d '\r' 2>/dev/null < "$1" | awk -v file="$1" '
        function bad(why) { print file ": " why; failed = 1; exit 1 }
        { line[NR] = $0 }
        END {
            if (failed) exit 1
            if (NR != 9) bad("has " NR " lines, not 9")
            h = "[0-9A-F][0-9A-F][0-9A-F][0-9A-F]"
            if (line[1] !~ /^video mode: [0-9]+$/) bad("line 1: " line[1])
            split("08 09 1C 23 24", v, " ")
            for (i = 1; i <= 5; i++)
                if (line[i + 1] !~ ("^int " v[i] ": " h ":" h "$"))
                    bad("line " i + 1 ": " line[i + 1])
            if (line[7] !~ /^pit reload: [0-9]+$/) bad("line 7: " line[7])
            r = substr(line[7], 13) + 0
            if (r < 1024 || r > 65536 || r % 1024 != 0)
                bad("line 7: " line[7])
            if (line[8] !~ /^speaker: [0-3]$/) bad("line 8: " line[8])
            if (line[9] !~ /^free memory: [0-9]+ paragraphs$/)
                bad("line 9: " line[9])
        }'
}

# states_ok BEFORE AFTER BEFORE-STATUS AFTER-STATUS: succeeds if state.exe
# exited with 0 both times, both records are complete (record_ok), and
# they are identical. Otherwise sets why.
states_ok() {
    why=
    for f in "$3" "$4"; do
        s=$(status "$f")
        if [ "$s" != 0 ]; then
            why="state.exe exited with ${s:-nothing recorded} ($f)"
            return 1
        fi
    done
    for f in "$1" "$2"; do
        if ! out=$(record_ok "$f"); then
            why="incomplete state record: $out"
            return 1
        fi
    done
    if ! cmp -s "$1" "$2"; then
        why="machine state changed:
$(diff "$1" "$2" | sed 's/^/    /')"
        return 1
    fi
}

# rc STEP EXPECTED-STATUS
# Checks the exit status, and that the machine state after the step is
# valid and the same as before it.
rc() {
    got=$(status "R$1.TXT")
    if [ "$got" = "$2" ]; then
        ok
    else
        not_ok "step $1: exit status ${got:-missing}, expected $2"
    fi
    if states_ok "S$1A.TXT" "S$1B.TXT" "R$1A.TXT" "R$1B.TXT"; then
        ok
    else
        not_ok "step $1: $why"
    fi
}

# rejects NAME BEFORE AFTER BEFORE-STATUS AFTER-STATUS: states_ok must
# fail for these
rejects() {
    name=$1
    shift
    if states_ok "$@"; then
        not_ok "harness: accepted $name"
    else
        ok
    fi
}

# baseline STEP: the state before STEP is the BIOS's own: text mode 3,
# the PIT at 18.2 Hz, the speaker off
baseline() {
    for want in 'video mode: 3' 'pit reload: 65536' 'speaker: 0'; do
        if tr -d '\r' 2>/dev/null < "S$1A.TXT" | grep -qx "$want"; then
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

# A failed PIT measurement exits with 2 and says so, and identical failed
# records are rejected, by their status and by their contents alone.
# So are identical records that are truncated, malformed or from before
# the measurement could fail. A good record against itself passes.
echo rc0 > R0.TXT
check "harness: state /ticks:0 exits with 2" [ "$(status RX6A.TXT)" = 2 ]
check "harness: state /ticks:0 says so" grep -q '^pit reload: failed' X6A.TXT
rejects "a failed measurement (status)" X6A.TXT X6B.TXT RX6A.TXT RX6B.TXT
rejects "a failed measurement (contents)" X6A.TXT X6B.TXT R0.TXT R0.TXT
tr -d '\r' < S1A.TXT | head -5 > T1.TXT
rejects "a truncated record" T1.TXT T1.TXT R0.TXT R0.TXT
tr -d '\r' < S1A.TXT | sed 's/^int 08: \(....\):/int 08: \1-/' > T2.TXT
rejects "a malformed vector" T2.TXT T2.TXT R0.TXT R0.TXT
tr -d '\r' < S1A.TXT | sed 's/^pit reload: .*/pit reload: 0/' > T3.TXT
rejects "a PIT reload of 0" T3.TXT T3.TXT R0.TXT R0.TXT
tr -d '\r' < S1A.TXT > T4.TXT
echo extra >> T4.TXT
rejects "an extra line" T4.TXT T4.TXT R0.TXT R0.TXT
rejects "a missing record" T9.TXT T9.TXT R0.TXT R0.TXT
check "harness: a good record passes" states_ok S1A.TXT S1A.TXT R0.TXT R0.TXT
baseline 1
baseline 20
baseline 30

# expect STEP < expected-lines; compares ON.TXT with CRs removed
expect() {
    tr -d '\r' 2>/dev/null < "O$1.TXT" > got.txt
    cat > want.txt
    if cmp -s got.txt want.txt; then
        ok
    else
        not_ok "step $1: output differs"
        diff want.txt got.txt | sed 's/^/    /'
    fi
}

# blank_capture STEP FILE: a capture of a screen with nothing drawn
blank_capture() {
    if out=$(python3 -I "$top/scripts/check-captures" --blank "$work/$2" 2>&1); then
        ok
    else
        not_ok "step $1: $out"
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
rc 7 0
expect 7 < /dev/null
blank_capture 7 H.CAP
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
machine changed: 3
EOS
# Ignore only: Ignore, and the timer stays for the orderly exit
rc 88 0
expect 88 <<'EOS'
action: 0
code: 2
drive: 1
pending: 1
DOS calls: 0
machine changed: 3
EOS
# Retry only, or nothing but Abort: DOS would turn Fail into Abort, so
# the handler restores the machine itself, with no DOS call, and aborts
rc 89 0
expect 89 <<'EOS'
action: 2
code: 2
drive: 1
pending: 1
DOS calls: 0
machine changed: 0
EOS
rc 90 0
expect 90 <<'EOS'
action: 2
code: 2
drive: 1
pending: 1
DOS calls: 0
machine changed: 0
EOS
rc 15 1
expect 15 < /dev/null
# a second install changes nothing and does not chain to itself; restoring
# twice is harmless
rc 91 0
expect 91 <<'EOS'
installed: 3
installed again: 3
vector is agi16's: yes
previous is agi16's: no
ticking: yes
restored: 0
vector is agi16's: no
restored again: 0
EOS
# atexit failing: status 3 before anything changed
rc 92 3
expect 92 <<'EOS'
agi16: cannot register the exit handler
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
rc 14 1
expect 14 < /dev/null

# /check: the sizes are the VOL headers' lengths, as scripts/agi-opcodes
# reads them; the heap peak is the four directory files, OBJECT,
# WORDS.TOK and the largest resource, plus for a logic the load-time
# scan's bitmap (a bit per byte of bytecode, rounded up)
rc 40 0
expect 40 <<'EOS'
logic 0: 34 bytes
logic 1: 32 bytes
objects: 1, animated: 16
words: 0
heap peak: 105 bytes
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
heap peak: 120 bytes
EOS
# 3 (LOGDIR) + 8 (OBJECT) + 53 (WORDS.TOK) + 65,530 (logic 0) + 8,191
# (the scan's bitmap of logic 0's 65,525 bytes of bytecode)
rc 45 0
expect 45 <<'EOS'
logic 0: 65530 bytes
objects: 1, animated: 16
words: 0
heap peak: 73785 bytes
EOS

# the interpreter without video: the commands of modules not written yet
# are marked [pending]. Each trace was checked by hand against the
# bytecode, and the messages against scripts/agi-opcodes' decryption.
rc 46 0
expect 46 <<'EOS'
1 0:0000 if (!isset(f200)) -> true
1 0:0007 set(f200)
1 0:0009 assignn(v10,2)
1 0:000C set.key(0,44,c1)
1 0:0010 new.room(1)
2 0:0000 if (!isset(f200)) -> false
2 0:0012 if (controller(c1)) -> false
2 0:001A call.v(v0)
2 1:0000 if (isset(f5)) -> true
2 1:0006 print(m1) "Hello, World!"
2 1:0008 quit(1)
EOS
rc 47 0
expect 47 <<'EOS'
1 0:0000 if (!isset(f200)) -> true
1 0:0007 set(f200)
1 0:0009 assignn(v10,2)
1 0:000C set.key(0,44,c1)
1 0:0010 set(f201)
1 0:0012 new.room(1)
2 0:0000 if (!isset(f200)) -> false
2 0:0014 if (controller(c1)) -> false
2 0:001C call.v(v0)
2 1:0000 if (isset(f5)) -> true
2 1:0006 assignn(v200,0)
2 1:0009 load.pic(v200)
2 1:000B draw.pic(v200)
2 1:000D discard.pic(v200)
2 1:000F animate.obj(o0)
2 1:0011 load.view(0)
2 1:0013 set.view(o0,0)
2 1:0016 if (isset(f201)) -> true
2 1:001C reset(f201)
2 1:001E position(o0,80,140)
2 1:0022 draw(o0)
2 1:0024 show.pic()
2 1:0025 print(m1) "You are on a sandy beach on Gull Island. Above you, the old lighthouse stands on its headland."
2 1:0027 if (equaln(v2,2)) -> false
2 1:0030 return()
2 0:001E return()
3 0:0000 if (!isset(f200)) -> false
3 0:0014 if (controller(c1)) -> false
3 0:001C call.v(v0)
3 1:0000 if (isset(f5)) -> false
3 1:0027 if (equaln(v2,2)) -> false
3 1:0030 return()
3 0:001E return()
EOS
# scripts/make-fixtures' CONTROL: each branch sets its own variable.
# Tests in [brackets] were skipped by short-circuiting; has is not
# implemented, so had it run, agi16 would have stopped (step 85, rhas)
rc 48 0
expect 48 <<'EOS'
1 0:0000 if ((isset(f5) || [isset(f6)])) -> true
1 0:000A assignn(v50,1)
1 0:000D goto 0013
1 0:0013 if ((isset(f6) || equaln(v0,1))) -> false
1 0:0024 assignn(v51,2)
1 0:0027 if (!isset(f6) && (equaln(v0,9) || !isset(f7))) -> true
1 0:0036 assignn(v52,1)
1 0:0039 if (isset(f6) && ([isset(f5)])) -> false
1 0:0049 assignn(v53,2)
1 0:004C if () -> true
1 0:0050 assignn(v54,1)
1 0:0053 goto 005C
1 0:005C goto 0056
1 0:0056 assignn(v55,1)
1 0:0059 goto 005F
1 0:005F if (isset(f6) && [has(i0)]) -> false
1 0:006A if ((isset(f5) || [has(i0)]) && equaln(v0,0)) -> true
1 0:0077 assignn(v57,1)
1 0:007A if (isset(f6) && ([has(i0)] || [isset(f5)])) -> false
1 0:0089 if ((!isset(f5) || isset(f5))) -> true
1 0:0094 assignn(v59,1)
1 0:0097 return()
EOS

# timing STEP CYCLES MIN-TICKS MAX-TICKS: a /stats record (docs/HARDWARE.md,
# "Timer interrupt contract"). The cycles all ran; the timer ticked at
# 60 Hz, so the ticks are within the range; and the handler chained to
# the BIOS once per 65,536 PIT counts, so the BIOS clock advanced by
# ticks x 19,886 / 65,536, give or take one for where the two reads fell.
timing() {
    tr -d '\r' 2>/dev/null < "O$1.TXT" | awk -v cycles="$2" -v lo="$3" -v hi="$4" '
        /^cycles: / { c = $2 }
        /^ticks: / { t = $2 }
        /^bios ticks: / { b = $3 }
        END {
            if (c != cycles) { print "cycles " c ", expected " cycles; exit 1 }
            if (t == "" || t < lo || t > hi) {
                print "ticks " t ", expected " lo "-" hi; exit 1
            }
            want = int(t * 19886 / 65536)
            if (b == "" || b < want - 1 || b > want + 1) {
                print "bios ticks " b ", expected " want " (+-1)"; exit 1
            }
        }'
}

# timing_check STEP CYCLES MIN-TICKS MAX-TICKS
timing_check() {
    if out=$(timing "$@"); then ok; else not_ok "step $1: $out"; fi
}

# v10 = 2 from cycle 1, so each of cycles 2-31 starts 6 ticks after the
# one before: 180 ticks, and up to 3 more for the work itself
rc 49 0
timing_check 49 31 180 183
# /fast ignores v10: far less than a tick a cycle
rc 87 0
timing_check 87 31 0 30

# capture_check STEP PREFIX: the /gfxtest captures match the host's own
# expansion of the test screens (scripts/check-captures)
capture_check() {
    if out=$(python3 -I "$top/scripts/check-captures" "$work/$2" 2>&1); then
        ok
    else
        not_ok "step $1: $out"
    fi
}

# map_check STEP MAP DUMP: a dump's planes against a hand-authored map
# (MAP is a name in tests/expect/pics, or DIR/NAME in tests/expect)
map_path() {
    case $1 in
    */*) echo "$top/tests/expect/$1.map" ;;
    *) echo "$top/tests/expect/pics/$1.map" ;;
    esac
}
map_check() {
    if out=$(python3 -I "$top/scripts/check-dump" "$(map_path "$2")" "$work/$3" 2>&1); then
        ok
    else
        not_ok "step $1: $out"
    fi
}

# map_capture STEP MAP CAPTURE: a capture of the picture in a map
map_capture() {
    if out=$(python3 -I "$top/scripts/check-captures" --map "$(map_path "$2")" "$work/$3" 2>&1); then
        ok
    else
        not_ok "step $1: $out"
    fi
}

for s in "95 plines PL" "96 pfill PF" "97 ppens PP"; do
    set -- $s
    rc "$1" 0
    expect "$1" < /dev/null
    map_check "$1" "$2" "$3.DMP"
done
rc 98 0
expect 98 < /dev/null
map_capture 98 plines PLV.CAP
map_check 98 plines PLV.DMP
rc 99 0
expect 99 < /dev/null
map_capture 99 pfill PFV.CAP
rc 100 0
expect 100 < /dev/null
map_capture 100 ppens PPV.CAP
rc 101 2
expect 101 <<'EOS'
agi16: picture 0, offset 0x001C: the fill's span stack (1 entries) is full
EOS
rc 102 2
expect 102 <<'EOS'
logic 0: 6 bytes
agi16: picture 0, offset 0x0007: no end (FF) within the resource
EOS
rc 103 2
expect 103 <<'EOS'
logic 0: 6 bytes
agi16: picture 0, offset 0x0002: unknown command 0xFB
EOS
rc 104 2
expect 104 <<'EOS'
logic 0: 6 bytes
agi16: picture 0, offset 0x0003: command 0xF0 has no argument
EOS
rc 105 2
expect 105 <<'EOS'
logic 0: 6 bytes
agi16: picture 0, offset 0x0000: a command was expected, not 0x05
EOS
# incomplete coordinate groups: the command's offset and kind
for s in "111 F4 0x0002" "112 F5 0x0002" "113 F7 0x0002"; do
    set -- $s
    rc "$1" 2
    expect "$1" <<EOS
logic 0: 6 bytes
agi16: picture 0, offset $3: command 0x$2 has an incomplete first point
EOS
done
for s in "114 F6" "115 F8" "116 FA"; do
    set -- $s
    rc "$1" 2
    expect "$1" <<EOS
logic 0: 6 bytes
agi16: picture 0, offset 0x0002: command 0x$2 ends with an incomplete point
EOS
done
rc 117 2
expect 117 <<'EOS'
logic 0: 6 bytes
agi16: picture 0, offset 0x0004: command FA ends with an incomplete texture and point
EOS
# picture 0 (plines) drawn and shown, then picture 1 (pfill) drawn: the
# buffer, and so the dump, holds pfill; the screen still shows plines
# until show.pic, as in pshow
rc 118 0
expect 118 < /dev/null
map_check 118 pfill NS.DMP
map_capture 118 plines NS.CAP
rc 119 0
expect 119 < /dev/null
map_check 119 pfill SH.DMP
map_capture 119 pfill SH.CAP

# fill_check STEP CASE DUMP: the fills of a FILL_CASES picture against
# scripts/check-fill's own breadth-first search
fill_check() {
    if out=$(python3 -I "$top/scripts/check-fill" "$2" "$work/$3" 2>&1); then
        ok
    else
        not_ok "step $1: $out"
    fi
}
n=0
for case in frooms fcomb fisland fsnake fscreen fapart; do
    rc $((120 + n)) 0
    expect $((120 + n)) < /dev/null
    fill_check $((120 + n)) $case F$n.DMP
    n=$((n + 1))
done
# the corridors that turn back (each of the span fill's two look-back
# branches is needed here)
rc 127 0
expect 127 < /dev/null
fill_check 127 fturn F7.DMP

# the state game after 3 cycles: exactly its variables and flags (f5,
# set for the first cycle, is clear again; f9, sound on, is set at start)
rc 126 0
expect 126 < /dev/null
if out=$(python3 -I "$top/scripts/check-dump" --state 3 2=1,7=128,50=77,254=3,255=255 0,7,8,9,15,16,200,255 "$work/ST.DMP" 2>&1); then
    ok
else
    not_ok "step 126: $out"
fi

# objects: the state worked out by hand, and the planes in
# tests/expect/objs (its README gives the rules, including the skipped
# first step)
obj_expect() {
    s=$1
    d=$2
    shift 2
    if out=$(python3 -I "$top/scripts/check-dump" --expect "$work/$d" "$@" 2>&1); then
        ok
    else
        not_ok "step $s: $out"
    fi
}
for s in "130 oright O0" "131 oleft O1" "132 oup O2" "133 odown O3" \
         "134 oplace O4" "135 ocontrol8 O5" "136 ocontrol40 O6" \
         "137 opri O7" "138 ocontact O8" "139 oroom O9" "142 ohide OH" \
         "143 oright MO" "145 ofar OF" "146 olayers14 OL1" \
         "147 olayers21 OL2"; do
    set -- $s
    rc "$1" 0
    expect "$1" < /dev/null
    map_check "$1" "objs/$2" "$3.DMP"
done
obj_expect 130 O0.DMP v2=0 o0.x=56 o0.y=100 o0.loop=0 o0.cel=0 o0.dir=3 o0.pri=9 o0.flags=15
obj_expect 143 MO.DMP v2=0 o0.x=56 o0.y=100 o0.loop=0 o0.cel=0
obj_expect 131 O1.DMP v2=4 o0.x=0 o0.y=100 o0.loop=1 o0.cel=1 o0.dir=7
obj_expect 132 O2.DMP v2=1 o0.x=40 o0.y=37 o0.loop=3 o0.pri=4
obj_expect 133 O3.DMP v2=3 o0.x=40 o0.y=167 o0.loop=2 o0.pri=14
obj_expect 134 O4.DMP v2=0 o0.x=49 o0.y=101 o1.x=70 o1.y=37 o1.pri=4 o1.flags=15
obj_expect 135 O5.DMP o0.x=27 f3=1 f0=0 f1=0
obj_expect 136 O6.DMP o0.x=46 f3=0 f0=1
obj_expect 137 O7.DMP o0.x=39 f3=1 f1=0
obj_expect 142 OH.DMP o0.x=39 f1=1
obj_expect 138 O8.DMP o0.x=55 o0.y=100 o1.x=60 o1.y=100
obj_expect 139 O9.DMP v0=1 v1=0 v2=0 o0.x=3 o0.y=100
obj_expect 145 OF.DMP o0.x=0 o0.y=100
obj_expect 146 OL1.DMP o0.x=31 o0.y=101 o0.loop=3 o1.x=30 o1.y=100 o1.cel=0
obj_expect 147 OL2.DMP o0.x=31 o0.y=108 o0.loop=2 o0.pri=10 o1.cel=1
map_capture 147 objs/olayers21 OL2.CAP
# draw.pic in the same cycle as a marked change: the marks are forgotten
rc 148 0
expect 148 < /dev/null
map_check 148 objs/onoshow2-dump ON2.DMP
map_capture 148 objs/onoshow2-screen ON2.CAP
# a 100 x 100 object's save area is freed after new.room: in room 1 the
# heap holds the same in obig as in osmall
rc 166 0
rc 167 0
hb=$(tr -d '\r' < O166.TXT | sed -n 's/^heap in use: //p')
hs=$(tr -d '\r' < O167.TXT | sed -n 's/^heap in use: //p')
if [ -n "$hb" ] && [ "$hb" = "$hs" ]; then
    ok
else
    not_ok "step 166: heap in use ${hb:-?} after the big object's room, ${hs:-?} after the small one's"
fi
# with video: the mirrored cel on the screen, on SVGA and the EGA 8086
map_capture 131 objs/oleft O1.CAP
rc 144 0
expect 144 < /dev/null
map_capture 144 objs/oleft MO1.CAP
# draw.pic without show.pic: the buffer has the new picture, the screen
# keeps what was last blitted
rc 140 0
expect 140 < /dev/null
map_check 140 objs/onoshow-dump ON.DMP
map_capture 140 objs/onoshow-screen ON.CAP
# Questive's ego, drawn where its room logic puts it (no oracle for the
# picture yet)
rc 141 0
expect 141 < /dev/null
obj_expect 141 EG.DMP o0.x=80 o0.y=140 o0.view=0 o0.loop=0 o0.pri=12 o0.flags=15

# input. 180: the ego walk, recorded at each dump line, and the end of
# the run, when Alt-Z quit in cycle 21
rc 180 0
expect 180 < /dev/null
check "step 180: records" python3 -I "$top/scripts/check-dump" --records 2,10,13,20,21 "$work/K1.DMP"
obj_expect 180 K1.DMP@2 v6=0 o0.x=80 o0.y=140 o0.dir=0
obj_expect 180 K1.DMP@10 v6=3 o0.x=88 o0.y=140 o0.dir=3 o0.loop=0
obj_expect 180 K1.DMP@13 v6=0 o0.x=88 o0.y=140 o0.dir=0
obj_expect 180 K1.DMP@20 v6=1 o0.x=88 o0.y=133 o0.dir=1 o0.loop=3
obj_expect 180 K1.DMP@21 o0.x=88 o0.y=133
# 181: the capture line's screen is the dump line's buffer
rc 181 0
expect 181 < /dev/null
check "step 181: records" python3 -I "$top/scripts/check-dump" --records 10,12 "$work/K2.DMP"
obj_expect 181 K2.DMP@10 o0.x=88
check "step 181: capture" python3 -I "$top/scripts/check-captures" --dump "$work/K2.DMP@10" "$work/K2.CAP"
check "step 181: final capture" python3 -I "$top/scripts/check-captures" --dump "$work/K2.DMP@12" "$work/K2E.CAP"
# 182: mapped keys set their controllers (the first mapping of "a"), for
# their cycle only, and not v19; another key sets v19; a direction
# pressed twice in one cycle starts ego (both against its direction
# before the cycle); Home turns, Home again stops; the keypad's 5 stops
rc 182 0
expect 182 < /dev/null
check "step 182: records" python3 -I "$top/scripts/check-dump" --records 3,4,5,6,7,9,10 "$work/K3.DMP"
obj_expect 182 K3.DMP@3 v203=1 v204=1 v206=1 v207=0 v19=0
obj_expect 182 K3.DMP@4 v203=0 v204=0 v206=0 v19=98
obj_expect 182 K3.DMP@5 v19=0 v6=3 o0.dir=3
obj_expect 182 K3.DMP@6 v6=8 o0.dir=8
obj_expect 182 K3.DMP@7 v6=0 o0.dir=0
obj_expect 182 K3.DMP@9 v6=0 o0.dir=0
# 183: q is controller 5, which quits
rc 183 0
expect 183 < /dev/null
check "step 183: records" python3 -I "$top/scripts/check-dump" --records 6 "$work/K4.DMP"
# 184: a scripted Ctrl-Break (the key 0000h from /keys), with video:
# status 4, the machine restored (rc). This takes the same path as the
# BIOS's 0000h; a Ctrl-Break from a real keyboard (BIOS, INT 23h) is a
# hardware check still to do.
rc 184 4
expect 184 <<'EOS'
agi16: stopped by Ctrl-Break
EOS
# 185: real keys through INT 16h, typed by DOSBox-X's AUTOTYPE: Right,
# then q three times, half a second apart, a second after the batch went
# on; ego walking right when q quit, well before the 400th cycle (at
# cycle 29 when idle). q is typed three times because AUTOTYPE once lost
# a key on a loaded host. The q's left over cannot matter: the steps
# after it in this batch use /keys (which drains the keyboard), stop on a
# usage error, or check only an error message; the other batches are
# separate DOSBox-X runs.
rc 185 0
expect 185 < /dev/null
obj_expect 185 K6.DMP v6=3 o0.dir=3 v10=1
k6=$(python3 -I - "$work/K6.DMP" <<'EOS'
import sys
data = open(sys.argv[1], "rb").read()
print(int.from_bytes(data[10:14], "little"))
EOS
)
if [ -n "$k6" ] && [ "$k6" -lt 400 ]; then ok; else not_ok "step 185: quit in cycle ${k6:-?}, expected before 400"; fi
# bad key scripts: usage errors, before anything changes
keys_message() {
    case $1 in
    kmissing)  echo "KB$2.TXT: not found" ;;
    korder)    echo "KB$2.TXT: line 2: the cycles are out of order" ;;
    kzero)     echo "KB$2.TXT: line 1: cycles start at 1" ;;
    kaction)   echo "KB$2.TXT: line 1: unknown action" ;;
    kname)     echo "KB$2.TXT: line 1: unknown key name" ;;
    krange)    echo "KB$2.TXT: line 1: not a number in range" ;;
    knonum)    echo "KB$2.TXT: line 1: a number is missing" ;;
    kextra)    echo "KB$2.TXT: line 1: more than the action takes" ;;
    knodump)   echo "KB$2.TXT: line 1: dump needs /dump:FILE" ;;
    knogfx)    echo "KB$2.TXT: line 1: capture needs video (not /nogfx)" ;;
    knoaction) echo "KB$2.TXT: line 1: an action is missing" ;;
    klines)    echo "KB$2.TXT: more than 4096 lines" ;;
    knul)      echo "KB$2.TXT: line 1: a NUL byte" ;;
    kcr)       echo "KB$2.TXT: line 1: a CR not followed by LF" ;;
    kneg|kplus|kover|khex)
               echo "KB$2.TXT: line 1: not a number in range" ;;
    esac
}
step=186
for case in $badkeys; do
    rc "$step" 1
    # a here-document, not a pipe: expect must run in this shell, or
    # its count of failures is lost
    expect "$step" <<EOS
agi16: $(keys_message "$case" "$step")
EOS
    step=$((step + 1))
done

# 204: /fault:close counts every file agi16 created: the dump file's
# close fails though a capture was created and closed meanwhile
rc 204 2
expect 204 <<'EOS'
agi16: KF.DMP: DOS error 6 while closing
EOS
# 205: strict numbers
rc 205 0
expect 205 < /dev/null
check "step 205: records" python3 -I "$top/scripts/check-dump" --records 3,4,5 "$work/KG.DMP"
obj_expect 205 KG.DMP@3 v19=10
obj_expect 205 KG.DMP@4 v206=1 v19=0
# 206: quit in cycle 6, then that cycle's dump and capture lines, as the
# cycle stands; then the end of the run (the same state)
rc 206 0
expect 206 < /dev/null
check "step 206: records" python3 -I "$top/scripts/check-dump" --records 6,6 "$work/KQ.DMP"
check "step 206: capture" python3 -I "$top/scripts/check-captures" --dump "$work/KQ.DMP@6:1" "$work/KQ.CAP"
check "step 206: final capture" python3 -I "$top/scripts/check-captures" --dump "$work/KQ.DMP@6+" "$work/KQE.CAP"
obj_expect 206 KQ.DMP@6:1 o0.x=20 o0.y=100
obj_expect 206 KQ.DMP@6:2 o0.x=20 o0.y=100
# 207-210: strict switch numbers: no sign, no overflow
for s in 207 208 209 210; do
    rc $s 1
    expect $s < /dev/null
done

# Text windows, checked against captures built from the text alone
# (scripts/check-captures --window, with G.FNT from step 16). Each
# window's text cell is worked out by hand: column (40 - widest) / 2,
# row ((20 - lines - 1) >> 1) + 2 (centred in 20 rows below the status
# line, NAGI).
# window STEP DUMP CAP COL ROW LINE...
window() {
    s=$1
    d=$2
    c=$3
    shift 3
    if out=$(python3 -I "$top/scripts/check-captures" --window "$work/$d" "$work/G.FNT" "$work/$c" "$@" 2>&1); then
        ok
    else
        not_ok "step $s: $out"
    fi
}
# 211: hello's greeting, 13 wide, 1 line: cell (13,11); Enter, then its
# quit(1); the window is gone from the final capture
rc 211 0
expect 211 < /dev/null
window 211 HE.DMP HW.CAP 13 11 "Hello, World!"
check "step 211: closed" python3 -I "$top/scripts/check-captures" --dump "$work/HE.DMP" "$work/HE.CAP"
# 212: room's description over its picture, wrapped at 30 columns into
# 4 lines, 28 wide: cell (6,9)
rc 212 0
expect 212 < /dev/null
window 212 RE.DMP RW.CAP 6 9 "You are on a sandy beach on" "Gull Island. Above you, the" "old lighthouse stands on its" "headland."
check "step 212: closed" python3 -I "$top/scripts/check-captures" --dump "$work/RE.DMP" "$work/RE.CAP"
# 213: tmsg's windows, 2 lines each (cell row 10) but the last
rc 213 0
expect 213 < /dev/null
check "step 213: records" python3 -I "$top/scripts/check-dump" --records 2,7,14 "$work/TM.DMP"
# the ignored "a" reached neither v19 nor anything else
obj_expect 213 TM.DMP@2 v19=0
# substitutions: 007 (v30 = 7, 3 digits), "pears" (message 2), the
# escaped %x as it is, 200 (v31); 31 characters wrap at the last space
window 213 TM.DMP@2 T2.CAP 7 10 "007 apples, pears and %x." "A=200"
# exactly 30 characters still break at the last space
window 213 TM.DMP@2 T3.CAP 9 10 "abcdefghij abcdefghij" "abcdefgh"
# no space: a hard break at 30
window 213 TM.DMP@2 T4.CAP 5 10 "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" "xxxxx"
# an escaped space is not a place to break
window 213 TM.DMP@2 T5.CAP 5 10 "aaaaaaaaaaaaaaaaaaaaaaaaa bbbb" "bbb"
# 800 characters: too verbose, 5 lines, 25 wide: cell (7,9)
window 213 TM.DMP@2 T6.CAP 7 9 "Message too verbose:" "" '"x x x x x x x x x x ..."' "" "Press ESC to continue."
# cycle 7's dump line comes before any reply, so it is taken while the
# timed window is open (v21 still 1); the window then closed by itself
# and cleared v21 (the end of the run)
obj_expect 213 TM.DMP@7 v21=1
obj_expect 213 TM.DMP@14 v21=0
# 19 lines fit: cell (19,2)
window 213 TM.DMP@2 T8.CAP 19 2 a a a a a a a a a a a a a a a a a a a
# 20 lines, counted at the line feeds: too verbose; the preview's line
# feeds are shown as spaces
window 213 TM.DMP@2 T9.CAP 7 9 "Message too verbose:" "" '"a a a a a a a a a a ..."' "" "Press ESC to continue."
# 200 line feeds: too verbose at once
window 213 TM.DMP@2 T10.CAP 7 9 "Message too verbose:" "" '"                    ..."' "" "Press ESC to continue."
# %m11, 1,200 characters (more than the text holds): too verbose, and
# the preview is the message's own text, "%m11", not built again; 22
# wide: cell (9,9)
window 213 TM.DMP@2 T11.CAP 9 9 "Message too verbose:" "" '"%m11..."' "" "Press ESC to continue."
# v300 and v65546 give nothing; a padding of 99999 is 10 digits
window 213 TM.DMP@2 T12.CAP 9 11 "[][][0000000007][200]"
# a message referring to itself 8 times, 8 deep: the budget ends it,
# with nothing to show: an empty window, cell (20,11)
window 213 TM.DMP@2 T13.CAP 20 11 ""
check "step 213: closed" python3 -I "$top/scripts/check-captures" --dump "$work/TM.DMP@14" "$work/TME.CAP"
# 214: a window waits and the script has no reply: a usage error
rc 214 1
expect 214 <<'EOS'
agi16: KN.TXT: cycle 2: a window waits for Enter or Esc, and the script has no reply for it
EOS
# 215: quit(0)'s prompt, 26 wide, 2 lines: cell (7,10); Esc plays on
# (a record at cycle 4), Enter in cycle 5 quits
rc 215 0
expect 215 < /dev/null
check "step 215: records" python3 -I "$top/scripts/check-dump" --records 4,5 "$work/TQ.DMP"
window 215 TQ.DMP@4 QP.CAP 7 10 "Press ENTER to quit." "Press ESC to keep playing."
# 216: a window left open (f15) while ego walks through it from x 40 to
# about 108: blits are clipped around it, so it is whole at cycle 70;
# ego, now beyond it, is on the screen as in the buffer. In cycle 75 a
# second window replaces it, and once that closes the screen is the
# buffer again.
rc 216 0
expect 216 < /dev/null
window 216 TW.DMP@70 TW.CAP 19 11 "Hi"
check "step 216: closed" python3 -I "$top/scripts/check-captures" --dump "$work/TW.DMP@76" "$work/TWE.CAP"

# 217: windows over a picture drawn but not shown keep it unseen.
# Picture 1 (blue) is in the buffer from cycle 2, the screen still shows
# picture 0 (empty, so white; the cycle 1 record): the window opens over
# white, and closing it, or replacing a window left up, puts white back.
# After show.pic (cycle 5) a window is left up over blue; picture 0 is
# drawn under it unshown (cycle 7); replacing and closing it puts blue
# back.
rc 217 0
expect 217 < /dev/null
check "step 217: records" python3 -I "$top/scripts/check-dump" --records 1,2,5,8,9 "$work/TV.DMP"
obj_expect 217 TV.DMP@1 vis.all=15
obj_expect 217 TV.DMP@2 vis.all=1
window 217 TV.DMP@1 V2.CAP 19 11 "Hi"
check "step 217: closed" python3 -I "$top/scripts/check-captures" --dump "$work/TV.DMP@1" "$work/V2E.CAP"
window 217 TV.DMP@1 V3.CAP 19 11 "Hi"
check "step 217: replaced" python3 -I "$top/scripts/check-captures" --dump "$work/TV.DMP@1" "$work/V4E.CAP"
check "step 217: shown" python3 -I "$top/scripts/check-captures" --dump "$work/TV.DMP@5" "$work/V5.CAP"
obj_expect 217 TV.DMP@8 vis.all=15
check "step 217: still blue" python3 -I "$top/scripts/check-captures" --dump "$work/TV.DMP@5" "$work/V8E.CAP"
# 218: the quit prompt waits for Enter or Esc with f15 set, with v21
# set, and with both, and leaves them as they are; Esc twice, then
# Enter quits in cycle 7
rc 218 0
expect 218 < /dev/null
check "step 218: records" python3 -I "$top/scripts/check-dump" --records 4,6,7 "$work/TQ2.DMP"
obj_expect 218 TQ2.DMP@4 f15=1 v21=0
obj_expect 218 TQ2.DMP@6 f15=0 v21=1
obj_expect 218 TQ2.DMP@7 f15=1 v21=1
# 220: on the 8086 at cycles=300, a message referring to itself 8 times
# 8 deep (16 million substitutions unbounded, cycle 2), and one
# referring to itself twice with 1,000 digits each time (cycle 3; with
# the digits uncounted, about 680,000 digits read), are ended by the
# budget well within 2 seconds (cycle 1 draws its picture too)
rc 220 0
t220=$(tr -d '\r' 2>/dev/null < O220.TXT | sed -n 's/^ticks: //p')
if [ -n "$t220" ] && [ "$t220" -lt 120 ]; then ok; else not_ok "step 220: ${t220:-?} ticks, expected under 120"; fi
note "self-referring messages on the 8086 at cycles=300: $t220 ticks for 4 cycles"
# Sound (HARDWARE.md, "Sound"). The sounds: 0 is 60 ticks, 20 sounding
# (divider 300), 20 silent by a divider of 0, 20 silent by full
# attenuation; 1 is 3,000 ticks sounding. v10 is 1 (3 ticks a cycle).
# snd.num and snd.note 65535: none; snd.speaker 3: sounding.
#
# 221: /sndtest's own voices: a speaker it has not used left alone, f9
# clear, replacement with a completion left pending, stopping, a shared
# flag and a note's length timed from its start, zero-length notes, the
# speaker off while they are skipped, forgetting
rc 221 0
expect 221 <<'EOS'
unused speaker kept on: 3
f9 clear, flag at once: 1
A ended, flag before the main loop sees it: 0
B started, A's flag: 1
B started, B's flag: 0
B playing, B's flag: 0
B playing, speaker: 3
B stopped, B's flag: 1
B stopped, speaker: 0
stopped again, B's flag: 0
shared flag, B started: 0
shared flag, B playing: 0
shared flag, B ended: 1
B's 30 ticks, 30 or 31 from the start: 1
ended, speaker: 0
zero notes, flag: 1
zero notes, 5 or 6 ticks: 1
gap, ticks on: 3
gap, ticks off: 2
gap, ticks on again: 3
gap, flag: 1
forget another, flag: 0
forget its own, flag: 1
forget its own, speaker: 0
EOS
# 222: sound 0 from cycle 2: its first note sounds (cycle 5, about tick
# 9), the second is silent by its divider (cycle 12, about 30), the third
# by its attenuation (cycle 19, about 51); each dump is about 10 ticks
# from a note's edge. The game runs on meanwhile, and f200 is first seen
# about 61 ticks in, about cycle 23 (v200 records it; the game quits).
rc 222 0
expect 222 < /dev/null
obj_expect 222 SS.DMP@1 f9=1 f200=0 snd.num=65535 snd.speaker=0
obj_expect 222 SS.DMP@5 f200=0 snd.num=0 snd.note=0 snd.speaker=3
obj_expect 222 SS.DMP@12 f200=0 snd.num=0 snd.note=1 snd.speaker=0
obj_expect 222 SS.DMP@19 f200=0 snd.num=0 snd.note=2 snd.speaker=0
obj_expect 222 SS.DMP@+ f200=1 snd.num=65535 snd.note=65535 snd.speaker=0
obj_expect 222 SS.DMP@+ v200=19..27
# 223: sound 1 (flag 201, from cycle 2) replaced in cycle 4 by sound 0
# (flag 202): the stop sets f201 at once and silences the speaker; the
# new sound's first note is read at the next tick, after the dump. f202
# is set only when sound 0 ends, about 20 cycles on.
rc 223 0
expect 223 < /dev/null
obj_expect 223 SR.DMP@3 f201=0 snd.num=1 snd.note=0 snd.speaker=3
obj_expect 223 SR.DMP@4 f201=1 f202=0 snd.num=0
obj_expect 223 SR.DMP@+ f202=1 snd.num=65535 snd.speaker=0
obj_expect 223 SR.DMP@+ v202=21..29
# 224: the same with one flag (203) for both: the stop's setting it is
# undone by the new sound's reset, and it is set when sound 0 ends
rc 224 0
expect 224 < /dev/null
obj_expect 224 SR2.DMP@3 f203=0 snd.num=1
obj_expect 224 SR2.DMP@4 f203=0 snd.num=0
obj_expect 224 SR2.DMP@+ f203=1 snd.num=65535 snd.speaker=0
obj_expect 224 SR2.DMP@+ v203=21..29
# 225: stop.sound in cycle 4 sets f204 and silences the speaker; reset in
# cycle 5, it stays clear past sound 0's end (cycle 30): set once
rc 225 0
expect 225 < /dev/null
obj_expect 225 SST.DMP@3 f204=0 snd.num=0 snd.speaker=3
obj_expect 225 SST.DMP@4 f204=1 snd.num=65535 snd.speaker=0
obj_expect 225 SST.DMP@5 f204=0
obj_expect 225 SST.DMP@30:1 f204=0 snd.num=65535 snd.speaker=0
# 226: new.room(1) in cycle 4 stops sound 0 before freeing it, setting
# f205 once
rc 226 0
expect 226 < /dev/null
obj_expect 226 SM.DMP@3 f205=0 snd.num=0 snd.speaker=3
obj_expect 226 SM.DMP@4 v0=1 f205=1 snd.num=65535 snd.speaker=0
obj_expect 226 SM.DMP@5 f205=0
obj_expect 226 SM.DMP@30:1 f205=0 snd.num=65535 snd.speaker=0
# 227: with f9 clear, sound sets f207 at once and plays nothing (cycle
# 2); with f9 set, sound 0 plays (f208, cycle 3); f9 cleared in cycle 5
# stops it at the start of cycle 6, setting f208
rc 227 0
expect 227 < /dev/null
obj_expect 227 SF.DMP@2 f9=0 f207=1 snd.num=65535 snd.speaker=0
obj_expect 227 SF.DMP@4 f9=1 f208=0 snd.num=0 snd.speaker=3
obj_expect 227 SF.DMP@5 f9=0 f208=0 snd.num=0
obj_expect 227 SF.DMP@6 f9=0 f208=1 snd.num=65535 snd.speaker=0
# 228-231: exits while sound 1 plays leave the speaker off and the timer
# restored (the state records): quit(1), which stops the sound first
# (f206 set in the last dump); a data error; Ctrl-Break; /cycles, whose
# last dump is taken still sounding
rc 228 0
expect 228 < /dev/null
obj_expect 228 SQ.DMP@+ f206=1 snd.num=65535 snd.speaker=0
rc 229 2
expect 229 <<'EOS'
agi16: logic 0, offset 0x01A7: draw.pic: picture 9 is not loaded
EOS
rc 230 4
expect 230 <<'EOS'
agi16: stopped by Ctrl-Break
EOS
rc 231 0
expect 231 < /dev/null
obj_expect 231 SC.DMP@3 f206=0 snd.num=1 snd.note=0 snd.speaker=3
# 232-236: sound errors: one never loaded; malformed sounds, at run time
# and under /check
rc 232 2
expect 232 <<'EOS'
agi16: logic 0, offset 0x01CD: sound: sound 0 is not loaded
EOS
rc 233 2
expect 233 <<'EOS'
agi16: sound 0, offset 0x0000: the voice offsets are cut off
EOS
rc 234 2
expect 234 <<'EOS'
agi16: sound 0, offset 0x0002: voice offset into the header, voice 1
EOS
rc 235 2
expect 235 <<'EOS'
logic 0: 8 bytes
agi16: sound 0, offset 0x0000: no FF FF at the end of voice 0
EOS
rc 236 2
expect 236 <<'EOS'
logic 0: 8 bytes
agi16: sound 0, offset 0x000A: a note cut off in voice 0
EOS
# 239: /check lists the sounds
rc 239 0
expect 239 <<'EOS'
logic 0: 1115 bytes
logic 1: 6 bytes
picture 0: 1 bytes
view 0: 64 bytes
view 1: 66 bytes
view 2: 813 bytes
sound 0: 27 bytes
sound 1: 17 bytes
objects: 1, animated: 16
words: 0
heap peak: 1339 bytes
EOS
# 237-238: on the 8086 at cycles=300, /sndtest, and sound 0 with video
rc 237 0
tr -d '\r' 2>/dev/null < O221.TXT > want237.txt
expect 237 < want237.txt
rc 238 0
expect 238 < /dev/null
obj_expect 238 MS.DMP@+ f200=1 snd.num=65535 snd.speaker=0
obj_expect 238 MS.DMP@+ v200=15..35
# 241 and 243 (the 8086): sound 0 plays on through a 90-tick window in
# cycle 3. As the window opens (its cycle's dump), the first note sounds;
# the sound ends inside the window, but f210 is still clear when the
# window closes (f152 records it, in the same cycle); the main loop sets
# it at the start of cycle 4, with the speaker off.
# (the loop's names are its own: obj_expect sets s and d)
for tx_step in 241 243; do
    tx_dump=TX.DMP
    [ $tx_step = 243 ] && tx_dump=MX.DMP
    rc $tx_step 0
    expect $tx_step < /dev/null
    obj_expect $tx_step $tx_dump@3 f210=0 snd.num=0 snd.note=0 snd.speaker=3
    obj_expect $tx_step $tx_dump@4 f210=1 f152=0 snd.num=65535 snd.speaker=0
done
# 242 and 244 (the 8086): the first dump, mid-note (cycle 6, about tick
# 12 of sound 0), creates the file, which can take tens of ticks (on the
# 8086, writing the record takes longer still); the sound is sampled
# before that: the first note, sounding, in the cycle's first ticks (at
# most 1 on the fast machine, 4 on the 8086, whose cycle takes longer)
for sa_step in 242 244; do
    sa_dump=SA.DMP
    sa_age=0..1
    [ $sa_step = 244 ] && sa_dump=MA.DMP && sa_age=0..4
    rc $sa_step 0
    expect $sa_step < /dev/null
    obj_expect $sa_step $sa_dump@6 snd.num=0 snd.note=0 snd.speaker=3 snd.age=$sa_age
done
# 240: the speaker on before agi16 (state /break:speaker), which stops
# a sound, plays one with f9 clear, changes room and quits without ever
# playing one: the state records before and after match, speaker on
rc 240 0
expect 240 < /dev/null
check "step 240: the speaker on before" grep -q '^speaker: 3' S240A.TXT
obj_expect 240 SO.DMP@+ f209=1 snd.num=65535 snd.speaker=3
# 245-246: control lines bound the priority fills, not the visual one
rc 245 0
expect 245 < /dev/null
map_check 245 pctrl PC.DMP
rc 246 0
expect 246 < /dev/null
map_capture 246 pctrl PCV.CAP
# map_pri_capture STEP MAP|DUMP CAPTURE: a capture of a priority screen
map_pri_capture() {
    case $2 in
    *.DMP*) pc_args="--pri-dump $work/$2" ;;
    *) pc_args="--pri-map $(map_path "$2")" ;;
    esac
    if out=$(python3 -I "$top/scripts/check-captures" $pc_args "$work/$3" 2>&1); then
        ok
    else
        not_ok "step $1: $out"
    fi
}
# 247-250, 257 (the 8086): show.pri.screen shows each hand-written
# picture's priority plane as its map has it, until a key; then the
# picture is back on the screen
for pr in "247 lines L" "248 fill F" "249 pens P" "250 ctrl C" "257 ctrl M"; do
    set -- $pr
    rc "$1" 0
    expect "$1" < /dev/null
    map_pri_capture "$1" "p$2" "PR$3.CAP"
    map_capture "$1" "p$2" "PR$3E.CAP"
done
# 251: with no display, show.pri.screen does nothing and waits for
# nothing
rc 251 0
expect 251 < /dev/null
map_check 251 pctrl PRV.DMP
# 252: a key script with no reply for it; 253: Ctrl-Break while it waits
rc 252 1
expect 252 <<'EOS'
agi16: KPN.TXT: cycle 1: show.pri.screen waits for a key, and the script has no reply for it
EOS
rc 253 4
expect 253 <<'EOS'
agi16: stopped by Ctrl-Break
EOS
# 254-256: the Questive pictures' priority screens (qpri0-2), against
# agi16's own dumps of them: these check the display of the priority
# plane only; the oracle for the planes is a local capture of 2.936
# running the same games (docs/ARCHITECTURE.md, "Oracles")
for qp in 0 1 2; do
    rc $((254 + qp)) 0
    expect $((254 + qp)) < /dev/null
    map_pri_capture $((254 + qp)) QP$qp.DMP@+ QP$qp.CAP
done
# 219: a reply that no window took (hello waits only in cycle 2)
rc 219 1
expect 219 <<'EOS'
agi16: KU.TXT: cycle 1: a reply that no window took
EOS

# views that fail the load-time check
view_message() {
    case $1 in
    vshort)   echo 'offset 0x0000: the header is cut off' ;;
    vnoloop)  echo 'offset 0x0002: no loops' ;;
    vlooptab) echo 'offset 0x0005: the loop table is cut off' ;;
    vloopoff) echo 'offset 0x0005: loop offset past the end, loop 0' ;;
    vnocel)   echo 'offset 0x0007: no cels in loop 0' ;;
    vceltab)  echo 'offset 0x0007: the cel table is cut off, loop 0' ;;
    vceloff)  echo 'offset 0x0008: cel offset past the end, cel 0' ;;
    vwidth0)  echo 'offset 0x000A: cel width not 1-160: 0' ;;
    vwidth)   echo 'offset 0x000A: cel width not 1-160: 161' ;;
    vheight0) echo 'offset 0x000B: cel height not 1-168: 0' ;;
    vheight)  echo 'offset 0x000B: cel height not 1-168: 169' ;;
    vmirror)  echo 'offset 0x000C: mirrored from a loop the view lacks: 1' ;;
    vrowend)  echo 'offset 0x000E: a cel row has no end (00), row 0' ;;
    vwide)    echo 'offset 0x000D: a cel row is wider than the cel, row 0' ;;
    vloophdr) echo 'offset 0x0005: loop offset into the header, loop 0' ;;
    vcelhdr)  echo "offset 0x0008: cel offset into its loop's table, cel 0" ;;
    esac
}
step=150
for case in $badviews; do
    rc "$step" 2
    expect "$step" <<EOS
logic 0: 6 bytes
agi16: view 0, $(view_message "$case")
EOS
    step=$((step + 1))
done
# object games that fail when run
rc 170 2
expect 170 <<'EOS'
agi16: logic 0, offset 0x0000: set.view: view 0 is not loaded
EOS
rc 171 2
expect 171 <<'EOS'
agi16: logic 0, offset 0x0002: draw: object 0 has no view
EOS
rc 172 2
expect 172 <<'EOS'
agi16: v6 (ego's direction) is 9, not 0-8
EOS
rc 173 2
expect 173 <<'EOS'
agi16: object 0: there is nowhere on the screen it can stand
EOS

# a Questive picture drawn and shown: no oracle yet (a person reviews
# it, docs/ARCHITECTURE.md, "Oracles"); it runs, and the machine is
# restored
rc 106 0

rc 16 0
expect 16 < /dev/null
capture_check 16 G
# with video, 3 cycles at v10 = 2: 2 waits of 6 ticks
rc 17 0
timing_check 17 3 12 15
rc 19 1
expect 19 < /dev/null
rc 24 2
expect 24 <<'EOS'
agi16: NODIR\X.CAP: DOS error 3 while creating
EOS
rc 25 2
expect 25 <<'EOS'
agi16: W.CAP: write fault (critical error 0x0A) while writing
EOS
rc 26 2
expect 26 <<'EOS'
agi16: W.CAP: the disk is full
EOS
rc 27 2
expect 27 <<'EOS'
agi16: W.CAP: DOS error 6 while closing
EOS
rc 94 3
expect 94 <<'EOS'
agi16: cannot register the exit handler
EOS
if [ -e F1.CAP ]; then not_ok "step 94: wrote F1.CAP"; else ok; fi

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
    lunkact)  printf '%s\n' 'agi16: logic 0, offset 0x0000: unknown action command 176' ;;
    lunktest) printf '%s\n' 'agi16: logic 0, offset 0x0001: unknown test command 19' ;;
    largs)    printf '%s\n' 'agi16: logic 0, offset 0x0000: the arguments run past the end of the bytecode' ;;
    lskip)    printf '%s\n' 'agi16: logic 0, offset 0x0000: jumps outside the bytecode' ;;
    lmid)     printf '%s\n' 'agi16: logic 0, offset 0x0000: jumps into the middle of a command at offset 4' ;;
    lback)    printf '%s\n' 'agi16: logic 0, offset 0x0000: jumps outside the bytecode' ;;
    lor)      printf '%s\n' 'agi16: logic 0, offset 0x0004: an or is not closed' ;;
    lnot)     printf '%s\n' 'agi16: logic 0, offset 0x0002: not is not followed by a test' ;;
    lsaid)    printf '%s\n' 'agi16: logic 0, offset 0x0001: the arguments run past the end of the bytecode' ;;
    rdeep)    printf '%s\n' 'agi16: logic 0, offset 0x0000: more than 32 logics deep in calls' ;;
    rmsg)     printf '%s\n' 'agi16: logic 0, offset 0x0000: message 3 does not exist' ;;
    rnoimp)   printf '%s\n' 'agi16: logic 0, offset 0x0000: action command increment is not implemented yet' ;;
    rnolog)   printf '%s\n' 'agi16: logic 5: not in LOGDIR' ;;
    rhas)     printf '%s\n' 'agi16: logic 0, offset 0x0003: test command has is not implemented yet' ;;
    lbigsaid) printf '%s\n' 'agi16: logic 0, offset 0xFF79: the arguments run past the end of the bytecode' ;;
    robj)     printf '%s\n' 'agi16: logic 0, offset 0x0000: animate.obj: object 20 does not exist' ;;
    rpicdir)  printf '%s\n' 'agi16: picture 5: not in PICDIR' ;;
    rviewdir) printf '%s\n' 'agi16: view 5: not in VIEWDIR' ;;
    rsnddir)  printf '%s\n' 'agi16: sound 5: not in SNDDIR' ;;
    rctl)     printf '%s\n' 'agi16: logic 0, offset 0x0000: set.key: controller 50 does not exist' ;;
    rpicff)   printf '%s\n' 'agi16: picture 0: not in PICDIR' ;;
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
step=80
for case in $runfail; do
    rc $step 2
    expect $step <<EOS
$(malformed_expect "$case")
EOS
    step=$((step + 1))
done
rc 86 2
expect 86 <<EOS
$(malformed_expect lbigsaid)
EOS
step=258
for case in $runfail2; do
    rc $step 2
    expect $step <<EOS
$(malformed_expect "$case")
EOS
    step=$((step + 1))
done
# the same run-time error in mode 0Dh: the message in text mode, and the
# mode restored (the state check)
rc 18 2
expect 18 <<EOS
$(malformed_expect robj)
EOS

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
rc 23 1
expect 23 < /dev/null
if [ -e C1.CAP ]; then not_ok "step 23: wrote C1.CAP without EGA"; else ok; fi
rc 22 0
expect 22 <<'EOS'
logic 0: 34 bytes
logic 1: 32 bytes
objects: 1, animated: 16
words: 0
heap peak: 105 bytes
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
machine changed: 3
EOS
# DOS 2.x sets no allowed-answer flags and allows Ignore: never Abort
rc 37 0
expect 37 <<'EOS'
action: 0
code: 2
drive: 1
pending: 1
DOS calls: 0
machine changed: 3
EOS
rc 38 0
expect 38 <<'EOS'
installed: 3
installed again: 3
vector is agi16's: yes
previous is agi16's: no
ticking: yes
restored: 0
vector is agi16's: no
restored again: 0
EOS
rc 33 2
expect 33 <<'EOS'
agi16: hello\VOL.0: read fault (critical error 0x0B) while reading
EOS
rc 34 0
expect 34 <<EOS
$(world_check)
EOS
rc 35 0
expect 35 < /dev/null
rc 39 0
expect 39 < /dev/null
capture_check 39 M
rc 28 0
expect 28 < /dev/null
blank_capture 28 M.CAP
# DOS 2.x: the write's critical error is not reported by DOS; dosio
# notices it all the same
rc 29 2
expect 29 <<'EOS'
agi16: W2.CAP: write fault (critical error 0x0A) while writing
EOS
# with video on the 8086: the mode set is outside the measured interval
rc 93 0
timing_check 93 31 180 189
rc 107 0
expect 107 < /dev/null
map_capture 107 pfill MPF.CAP
rc 108 0
expect 108 < /dev/null
map_check 108 ppens MPP.DMP
# measured, not gated (docs/MEMORY.md, "Speed"): the ticks of two
# back-to-back cycles of world, the first drawing its picture, without
# and with video; with video, the second also opens and closes its room
# description's window
rc 109 0
rc 110 0
note "world's picture on the 8086 at cycles=300:" \
    "$(tr -d '\r' 2>/dev/null < O109.TXT | sed -n 's/^ticks: //p') ticks to draw," \
    "$(tr -d '\r' 2>/dev/null < O110.TXT | sed -n 's/^ticks: //p') to draw and show, with the window (60 a second)"
# the same at XT speed: the 8086 at cycles=300 takes a few ticks more
rc 36 0
timing_check 36 31 180 189

# ------------------------------------------------------------------

echo "$pass passed, $fail failed"
if [ "$fail" -ne 0 ] || [ "${KEEP:-0}" = 1 ]; then
    echo "work directory: $work"
else
    rm -rf "$work"
fi
[ "$fail" -eq 0 ]

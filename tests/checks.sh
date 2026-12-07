# tests/checks.sh: the check helpers of tests/run.sh, sourced by it and
# by tests/host/harness.sh, which checks them. They count into pass and
# fail, read the step files in the current directory (and $work and
# $top), and every variable they set has its function's prefix, so that
# none can change a caller's: a loop over `for s in ...` survives a
# helper failing, where a shared s once ended the run under set -u.

ok()     { pass=$((pass + 1)); }
note()   { echo "note: $*"; }
not_ok() { echo "FAIL: $*"; fail=$((fail + 1)); }

# check NAME COMMAND...
check() {
    ck_name=$1
    shift
    if "$@"; then ok; else not_ok "$ck_name"; fi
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
    if [ ! -f "$1" ]; then
        echo "$1: missing"
        return 1
    fi
    tr -d '\r' < "$1" | awk -v file="$1" '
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
    for so_f in "$3" "$4"; do
        so_s=$(status "$so_f")
        if [ "$so_s" != 0 ]; then
            why="state.exe exited with ${so_s:-nothing recorded} ($so_f)"
            return 1
        fi
    done
    for so_f in "$1" "$2"; do
        if ! so_out=$(record_ok "$so_f"); then
            why="incomplete state record: $so_out"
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
# valid and the same as before it. A step the batch never reached has
# no status: it fails, naming the step.
rc() {
    rc_got=$(status "R$1.TXT")
    if [ "$rc_got" = "$2" ]; then
        ok
    else
        not_ok "step $1: exit status ${rc_got:-missing}, expected $2"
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
    rj_name=$1
    shift
    if states_ok "$@"; then
        not_ok "harness: accepted $rj_name"
    else
        ok
    fi
}

# expect STEP < expected-lines; compares ON.TXT with CRs removed. The
# expected lines are always read, so a here-document is consumed
# whatever happens. A missing ON.TXT (a batch that ended before the
# step) fails, even where no output is expected; so does a missing STEP.
expect() {
    ex_step=${1-}
    cat > want.txt
    if [ -z "$ex_step" ]; then
        not_ok "harness: expect without a step"
        return
    fi
    if [ ! -f "O$ex_step.TXT" ]; then
        not_ok "step $ex_step: no output recorded (O$ex_step.TXT is missing)"
        return
    fi
    tr -d '\r' < "O$ex_step.TXT" > got.txt
    if cmp -s got.txt want.txt; then
        ok
    else
        not_ok "step $ex_step: output differs"
        diff want.txt got.txt | sed 's/^/    /'
    fi
}

# obj_expect STEP DUMP ITEM...: scripts/check-dump --expect on a dump in
# $work (the objects' state worked out by hand, and other items)
obj_expect() {
    oe_step=$1
    oe_dump=$2
    shift 2
    if oe_out=$(python3 -I "$top/scripts/check-dump" --expect "$work/$oe_dump" "$@" 2>&1); then
        ok
    else
        not_ok "step $oe_step: $oe_out"
    fi
}

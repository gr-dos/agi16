#!/bin/sh
#
# scripts/dump-diff must report each difference between two dumps by
# name (pixel runs by row and column, variables, flags, object fields,
# sound fields, unknown sections), honour --ignore and --max, pick
# records as scripts/check-dump does, reject bad input with status 2,
# and draw the planes as PNG files with the EGA colours. The dumps are
# built here, field by field, as src/debug.c writes them. Run by
# `make check`.

set -u

top=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/agi16-dumpdiff.XXXXXX")
trap 'rm -rf "$work"' EXIT
pass=0
fail=0
dd="$top/scripts/dump-diff"

ok() { pass=$((pass + 1)); }
not_ok() { echo "FAIL: $1"; fail=$((fail + 1)); }

python3 -I - "$work" <<'PY'
import os, sys
out = sys.argv[1]
W, H = 160, 168

def sec(tag, data):
    return tag + len(data).to_bytes(4, "little") + data

def obj(n, x, y, flags):
    return bytes([n, 1, 0, 0]) + x.to_bytes(2, "little", signed=True) \
        + y.to_bytes(2, "little", signed=True) \
        + bytes([4, 0, 0, 1, 1, 1, flags, 0])

def record(cycle=3, vis=None, pri=None, vars_=None, flags=None,
           objs=None, snd=(0xFFFF, 0xFFFF, 0, 2), extra=b""):
    vis = vis if vis is not None else bytearray(W * H)
    pri = pri if pri is not None else bytearray([4]) * (W * H)
    vars_ = vars_ if vars_ is not None else bytearray(256)
    flags = flags if flags is not None else bytearray(32)
    objs = objs if objs is not None else [obj(0, 20, 100, 3),
                                          obj(1, -5, 50, 3)]
    # objs and snd: raw bytes as they are, or "omit" for no section
    if isinstance(snd, tuple):
        num, note, speaker, age = snd
        snd = (num.to_bytes(2, "little") + note.to_bytes(2, "little")
               + bytes([speaker, 0]) + age.to_bytes(2, "little"))
    if isinstance(objs, list):
        objs = b"".join(objs)
    return (b"AGI16DMP" + (1).to_bytes(2, "little")
            + cycle.to_bytes(4, "little") + sec(b"VIS ", bytes(vis))
            + sec(b"PRI ", bytes(pri)) + sec(b"VARS", bytes(vars_))
            + sec(b"FLAG", bytes(flags))
            + (b"" if objs == "omit" else sec(b"OBJS", objs))
            + (b"" if snd == "omit" else sec(b"SND ", snd)) + extra)

def base_vars():
    v = bytearray(256)
    v[2] = 1
    return v

def base_flags():
    f = bytearray(32)
    f[1] = 1          # f8
    return f

def write(name, data):
    with open(os.path.join(out, name), "wb") as f:
        f.write(data)

base = dict(vars_=base_vars(), flags=base_flags())
write("a.dmp", record(**base))
write("same.dmp", record(**base))

vis = bytearray(W * H)
vis[0] = 1
for x in range(10, 40):
    vis[20 * W + x] = 15
pri = bytearray([4]) * (W * H)
pri[167 * W + 159] = 9
v = base_vars()
v[12] = 5
f = bytearray(32)
f[1] = 0x80       # f15 set, f8 clear
write("b.dmp", record(cycle=5, vis=vis, pri=pri, vars_=v, flags=f,
                      objs=[obj(0, 21, 100, 3), obj(1, -5, 50, 7)],
                      snd=(1, 0, 3, 9), extra=sec(b"XTRA", b"abc")))
write("oneobj.dmp", record(objs=[obj(0, 20, 100, 3)], **base))
write("ext.dmp", record(extra=sec(b"XTRA", b"abd"), **base))
write("ext2.dmp", record(extra=sec(b"XTRA", b"abcd"), **base))
write("ext3.dmp", record(extra=sec(b"XTRA", b"abc"), **base))
stripes = bytearray(W * H)
for y in range(0, 6, 2):
    stripes[y * W] = 2
write("stripes.dmp", record(vis=stripes, **base))
write("multi.dmp", record(cycle=1, **base) + record(cycle=2, **base)
      + record(cycle=2, vars_=v, flags=base_flags()))
write("cut.dmp", record(**base)[:-3])

# malformed optional sections, and their legitimate absence
two = obj(0, 20, 100, 3) + obj(1, -5, 50, 3)
write("objlen.dmp", record(objs=two + b"\0", **base))
write("objnum.dmp", record(objs=obj(0, 20, 100, 3) + obj(5, -5, 50, 3), **base))
write("objpad.dmp", record(objs=two[:31] + b"\1", **base))
write("sndlen.dmp", record(snd=b"\xff\xff\xff\xff\0\0\2", **base))
write("sndpad.dmp", record(snd=b"\xff\xff\xff\xff\0\1\2\0", **base))
write("noopt.dmp", record(objs="omit", snd="omit", **base))
write("noopt2.dmp", record(objs="omit", snd="omit", **base))

# for the masks: white to black, black unchanged, black to white
mvis_a = bytearray(W * H)
mvis_b = bytearray(W * H)
mvis_a[5 * W + 1] = 15
mvis_b[5 * W + 3] = 15
write("ma.dmp", record(vis=mvis_a, **base))
write("mb.dmp", record(vis=mvis_b, **base))
PY

# run NAME STATUS ARGS... : dump-diff exits with STATUS; its output is in
# $work/NAME.out
run() {
    r_name=$1
    r_want=$2
    shift 2
    python3 -I "$dd" "$@" > "$work/$r_name.out" 2>&1
    r_got=$?
    if [ "$r_got" -eq "$r_want" ]; then ok
    else not_ok "$r_name: status $r_got, expected $r_want"; sed 's/^/    /' "$work/$r_name.out"; fi
}

# same NAME: $work/NAME.out is the here-document
same() {
    cat > "$work/want"
    if cmp -s "$work/want" "$work/$1.out"; then ok
    else not_ok "$1: output differs"; diff "$work/want" "$work/$1.out" | sed 's/^/    /'; fi
}

cd "$work" || exit 2

run same 0 a.dmp same.dmp
same same <<'EOS'
A: a.dmp (cycle 3)
B: same.dmp (cycle 3)
no differences
EOS

run all 1 a.dmp b.dmp
same all <<'EOS'
A: a.dmp (cycle 3)
B: b.dmp (cycle 5)
cycle: 3 -> 5
vis: 31 pixels differ, x 0-39, y 0-20
vis y 0, x 0: 0 -> 1
vis y 20, x 10-39: 0 -> 15
pri: 1 pixel differs, x 159-159, y 167-167
pri y 167, x 159: 4 -> 9
v12: 0 -> 5
f8: set -> clear
f15: clear -> set
o0.x: 20 -> 21
o1.flags: 3 (animated drawn) -> 7 (animated drawn updating)
snd.num: none -> 1
snd.note: none -> 0
snd.speaker: 0 -> 3
snd.age: 2 -> 9
section XTRA: only in B
EOS

run ignore 1 --ignore cycle,vis,snd.age,objs.x,snd.speaker,flags,o1.flags,pri,vars a.dmp b.dmp
same ignore <<'EOS'
A: a.dmp (cycle 3)
B: b.dmp (cycle 5)
snd.num: none -> 1
snd.note: none -> 0
section XTRA: only in B
EOS
run ignoreone 1 --ignore o0.x,o1.flags,cycle,vis,pri,vars,flags,snd a.dmp b.dmp
same ignoreone <<'EOS'
A: a.dmp (cycle 3)
B: b.dmp (cycle 5)
section XTRA: only in B
EOS

run objs 1 a.dmp oneobj.dmp
same objs <<'EOS'
A: a.dmp (cycle 3)
B: oneobj.dmp (cycle 3)
o1: only in A
EOS

run ext 1 ext.dmp ext2.dmp
run extsame 0 ext.dmp ext.dmp
run extonly 1 ext.dmp a.dmp
same extonly <<'EOS'
A: ext.dmp (cycle 3)
B: a.dmp (cycle 3)
section XTRA: only in A
EOS
run extcontents 1 ext.dmp ext3.dmp
same extcontents <<'EOS'
A: ext.dmp (cycle 3)
B: ext3.dmp (cycle 3)
section XTRA: 3 bytes -> 3 bytes, different contents
EOS
same ext <<'EOS'
A: ext.dmp (cycle 3)
B: ext2.dmp (cycle 3)
section XTRA: 3 bytes -> 4 bytes
EOS

run max 1 --max 1 a.dmp stripes.dmp
same max <<'EOS'
A: a.dmp (cycle 3)
B: stripes.dmp (cycle 3)
vis: 3 pixels differ, x 0-0, y 0-4
vis y 0, x 0: 0 -> 2
vis: 2 more runs
EOS

run multi 1 multi.dmp@1 multi.dmp@2:2
same multi <<'EOS'
A: multi.dmp@1 (cycle 1)
B: multi.dmp@2:2 (cycle 2)
cycle: 1 -> 2
v12: 0 -> 5
EOS
run multisame 0 multi.dmp@2:1 a.dmp --ignore cycle

# bad input: status 2, with the reason
run nosel 2 multi.dmp a.dmp
grep -q "3 records: name one with @CYCLE" nosel.out && ok || not_ok "nosel: no reason"
run ambiguous 2 multi.dmp@2 a.dmp
run cut 2 cut.dmp a.dmp
run missing 2 nothere.dmp a.dmp
run badignore 2 --ignore o0.colour a.dmp b.dmp
grep -q "unknown item 'o0.colour'" badignore.out && ok || not_ok "badignore: no reason"
run onefile 2 a.dmp
run three 2 a.dmp b.dmp same.dmp
run badmax 2 --max 0 a.dmp b.dmp

# malformed OBJS or SND: status 2, compared, ignored or only drawn
for bad in objlen objnum objpad sndlen sndpad; do
    case $bad in
    objlen) why="section 'OBJS' has 33 bytes, not a multiple of 16" ;;
    objnum) why="object record 1 is numbered 5" ;;
    objpad) why="object record 1: byte 15 is 1, not 0" ;;
    sndlen) why="section 'SND ' has 7 bytes, not 8" ;;
    sndpad) why="section 'SND ': byte 5 is 1, not 0" ;;
    esac
    run "$bad" 2 a.dmp "$bad.dmp"
    grep -qF "$why" "$bad.out" && ok || not_ok "$bad: no \"$why\""
    run "$bad-ignored" 2 --ignore objs,snd "$bad.dmp" a.dmp
    grep -qF "$why" "$bad-ignored.out" && ok || not_ok "$bad-ignored: no \"$why\""
    run "$bad-png" 2 --png "bad-$bad" "$bad.dmp"
    grep -qF "$why" "$bad-png.out" && ok || not_ok "$bad-png: no \"$why\""
    [ -e "bad-$bad-a-vis.png" ] && not_ok "$bad-png: drew it anyway" || ok
done
run noopt 0 noopt.dmp noopt2.dmp
run nooptpng 0 --png noopt noopt.dmp
run noopta 1 a.dmp noopt.dmp
same noopta <<'EOS'
A: a.dmp (cycle 3)
B: noopt.dmp (cycle 3)
o0: only in A
o1: only in A
snd: only in A
EOS

# --scale: 1 to 16
run scale16 0 --png s16 --scale 16 a.dmp
run scale17 2 --png s17 --scale 17 a.dmp
grep -q "more than 16" scale17.out && ok || not_ok "scale17: no reason"
run scalehuge 2 --png sh --scale 99999999999999999999999999 a.dmp
[ -e s17-a-vis.png ] || [ -e sh-a-vis.png ] && not_ok "scale: drew it anyway" || ok

# PNG files: the planes in the EGA colours, each AGI pixel 2*scale wide
# and scale high; the diff dims the pixels that are the same
run png 1 --png p a.dmp b.dmp
run png1 0 --png q --scale 1 a.dmp
run pngmask 1 --png m --scale 1 ma.dmp mb.dmp
for f in p-a-vis p-a-pri p-b-vis p-b-pri p-diff-vis p-diff-pri p-mask-vis \
        p-mask-pri q-a-vis q-a-pri m-mask-vis s16-a-vis; do
    [ -f "$f.png" ] && ok || not_ok "png: no $f.png"
done
for f in q-b-vis q-diff-vis q-mask-vis; do
    [ -e "$f.png" ] && not_ok "png: $f.png written for one dump" || ok
done
python3 -I - > png.out 2>&1 <<'PY'
import struct, zlib

def read(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "signature"
    pos, idat, ihdr = 8, b"", None
    while pos < len(data):
        n, = struct.unpack(">I", data[pos:pos + 4])
        kind, body = data[pos + 4:pos + 8], data[pos + 8:pos + 8 + n]
        crc, = struct.unpack(">I", data[pos + 8 + n:pos + 12 + n])
        assert zlib.crc32(kind + body) & 0xFFFFFFFF == crc, "crc"
        if kind == b"IHDR":
            ihdr = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat += body
        pos += 12 + n
    w, h, depth, ctype = ihdr[:4]
    assert (depth, ctype) == (8, 2), "RGB 8"
    raw = zlib.decompress(idat)
    rows = []
    for y in range(h):
        line = raw[y * (3 * w + 1):(y + 1) * (3 * w + 1)]
        assert line[0] == 0, "filter"
        rows.append(line[1:])
    return w, h, rows

def px(rows, x, y, scale):
    """AGI pixel (x, y), checking every image pixel it covers"""
    cs = {tuple(rows[y * scale + j][3 * (x * 2 * scale + i):
                                     3 * (x * 2 * scale + i) + 3])
          for j in range(scale) for i in range(2 * scale)}
    assert len(cs) == 1, "pixel (%d,%d) not uniform" % (x, y)
    return cs.pop()

checks = [
    ("p-a-vis", 2, (640, 336), [((0, 0), (0, 0, 0)), ((10, 20), (0, 0, 0))]),
    ("p-a-pri", 2, (640, 336), [((0, 0), (0xAA, 0, 0))]),
    ("p-b-vis", 2, (640, 336), [((0, 0), (0, 0, 0xAA)),
                                ((10, 20), (0xFF, 0xFF, 0xFF)),
                                ((39, 20), (0xFF, 0xFF, 0xFF)),
                                ((40, 20), (0, 0, 0))]),
    ("p-b-pri", 2, (640, 336), [((159, 167), (0x55, 0x55, 0xFF)),
                                ((0, 0), (0xAA, 0, 0))]),
    ("p-diff-vis", 2, (640, 336), [((10, 20), (0xFF, 0xFF, 0xFF)),
                                   ((0, 0), (0, 0, 0xAA))]),
    ("p-diff-pri", 2, (640, 336), [((159, 167), (0x55, 0x55, 0xFF)),
                                   ((0, 0), (0x2A, 0, 0))]),
    ("q-a-vis", 1, (320, 168), [((159, 167), (0, 0, 0))]),
    ("p-mask-vis", 2, (640, 336), [((10, 20), (0xFF, 0xFF, 0xFF)),
                                   ((0, 0), (0xFF, 0xFF, 0xFF)),
                                   ((40, 20), (0, 0, 0))]),
    ("p-mask-pri", 2, (640, 336), [((159, 167), (0xFF, 0xFF, 0xFF)),
                                   ((0, 0), (0, 0, 0))]),
    # white to black: black in the diff, as unchanged black is, but
    # white in the mask
    ("m-diff-vis", 1, (320, 168), [((1, 5), (0, 0, 0)), ((2, 5), (0, 0, 0)),
                                   ((3, 5), (0xFF, 0xFF, 0xFF))]),
    ("m-mask-vis", 1, (320, 168), [((1, 5), (0xFF, 0xFF, 0xFF)),
                                   ((2, 5), (0, 0, 0)),
                                   ((3, 5), (0xFF, 0xFF, 0xFF))]),
    ("s16-a-vis", 16, (5120, 2688), [((0, 0), (0, 0, 0)),
                                     ((159, 167), (0, 0, 0))]),
]
for name, scale, size, pixels in checks:
    try:
        w, h, rows = read(name + ".png")
        assert (w, h) == size, "size %dx%d" % (w, h)
        for (x, y), want in pixels:
            got = px(rows, x, y, scale)
            assert got == want, "(%d,%d) is %r, expected %r" % (x, y, got, want)
        print("ok", name)
    except AssertionError as e:
        print("FAIL", name, e)
print("done", len(checks))
PY
png_rc=$?
png_ok=$(grep -c '^ok ' png.out)
if [ "$png_rc" -eq 0 ] && grep -qx "done 12" png.out && [ "$png_ok" -eq 12 ]; then ok
else not_ok "png: decoding"; sed 's/^/    /' png.out; fi

if [ -e "$top/scripts/__pycache__" ]; then
    not_ok "scripts/__pycache__ was written"
fi
echo "dumpdiff: $pass passed, $fail failed"
[ "$fail" -eq 0 ]

#!/bin/sh
#
# The oracle tools (docs/ORACLES.md): scripts/shot-decode must decode
# screenshots in every PNG form an interpreter may save (colour types,
# bit depths, filters, whole-number scales, palettes a few levels off the
# EGA's) into the same capture, and refuse anything it cannot decode
# exactly, naming the pixel; scripts/cap-diff must compare captures,
# screenshots, dumps and maps, whole or by game area, with the oracle's
# game area lower or its screen moved; scripts/oracle-shots and
# scripts/oracle-compare must reject bad arguments before starting
# anything. The screenshots, captures and dumps are built here, without
# the scripts' own code. Run by `make check`.

set -u

top=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/agi16-oracle.XXXXXX")
trap 'rm -rf "$work"' EXIT

python3 -I - "$top" "$work" <<'PY'
import os, struct, subprocess, sys, zlib

top, work = sys.argv[1], sys.argv[2]
os.chdir(work)
passed = failed = 0


def ok(name, cond, detail=""):
    global passed, failed
    if cond:
        passed += 1
    else:
        failed += 1
        print("FAIL: %s%s" % (name, "\n    " + detail.replace("\n", "\n    ")
                              if detail else ""))


def run(tool, *args):
    r = subprocess.run((sys.executable, "-I", os.path.join(top, "scripts",
                                                           tool)) + args,
                       capture_output=True, text=True,
                       env=dict(os.environ, DISPLAY=""))
    return r.returncode, r.stdout + r.stderr


EGA = [(0x00, 0x00, 0x00), (0x00, 0x00, 0xAA), (0x00, 0xAA, 0x00),
       (0x00, 0xAA, 0xAA), (0xAA, 0x00, 0x00), (0xAA, 0x00, 0xAA),
       (0xAA, 0x55, 0x00), (0xAA, 0xAA, 0xAA), (0x55, 0x55, 0x55),
       (0x55, 0x55, 0xFF), (0x55, 0xFF, 0x55), (0x55, 0xFF, 0xFF),
       (0xFF, 0x55, 0x55), (0xFF, 0x55, 0xFF), (0xFF, 0xFF, 0x55),
       (0xFF, 0xFF, 0xFF)]
# an interpreter's palette, a few levels off the EGA's (as ScummVM's
# #AD0000 is)
OFF = [tuple(min(255, v + 3) if v == 0xAA else max(0, v - 2) if v == 0x55
             else v for v in c) for c in EGA]


def screen(f):
    return [[f(x, y) for x in range(320)] for y in range(200)]


PATTERN = screen(lambda x, y: (x // 8 + y // 3) % 16)


# ------------------------------------------------------------------
# PNG and capture writers, written here from the formats

def chunk(kind, data):
    return (struct.pack(">I", len(data)) + kind + data
            + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))


def paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    return a if pa <= pb and pa <= pc else b if pb <= pc else c


def filtered(lines, bpp):
    """Each row filtered with type y mod 5, so every filter is read."""
    out, prev = [], bytes(len(lines[0]))
    for y, line in enumerate(lines):
        f = y % 5
        r = bytearray()
        for i, x in enumerate(line):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            pred = [0, a, b, (a + b) // 2, paeth(a, b, c)][f]
            r.append((x - pred) & 0xFF)
        out.append(bytes([f]) + bytes(r))
        prev = line
    return b"".join(out)


def png(path, w, h, ctype, depth, lines, bpp, plte=None, trns=None,
        interlace=0, crc_ok=True, cut=False):
    body = (chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, depth, ctype, 0, 0,
                                       interlace))
            + (chunk(b"PLTE", plte) if plte else b"")
            + (chunk(b"tRNS", trns) if trns else b"")
            + chunk(b"IDAT", zlib.compress(filtered(lines, bpp))))
    if not crc_ok:
        body = body[:-1] + bytes([body[-1] ^ 1])
    data = b"\x89PNG\r\n\x1a\n" + body + chunk(b"IEND", b"")
    if cut:
        data = data[:-20]
    open(path, "wb").write(data)


def rgb_png(path, pix, pal=OFF, sx=1, sy=1, alpha=False, depth=8, **kw):
    lines = []
    for row in pix:
        line = bytearray()
        for c in row:
            for _ in range(sx):
                vals = list(pal[c]) + ([255] if alpha else [])
                for v in vals:
                    line += bytes([v, v]) if depth == 16 else bytes([v])
        lines += [bytes(line)] * sy
    n = 4 if alpha else 3
    png(path, len(pix[0]) * sx, len(pix) * sy, 6 if alpha else 2, depth,
        lines, n * depth // 8, **kw)


def palette_png(path, pix, depth):
    per = 8 // depth
    lines = []
    for row in pix:
        line = bytearray((len(row) + per - 1) // per)
        for x, c in enumerate(row):
            line[x // per] |= c << (8 - depth * (x % per + 1))
        lines.append(bytes(line))
    png(path, len(pix[0]), len(pix), 3, depth, lines, 1,
        plte=b"".join(bytes(c) for c in OFF))


def cap(pix):
    planes = [bytearray(8000) for _ in range(4)]
    for y in range(200):
        for x in range(320):
            for p in range(4):
                if pix[y][x] >> p & 1:
                    planes[p][y * 40 + x // 8] |= 0x80 >> (x % 8)
    return (b"AGI16CAP" + bytes([1, 0, 0x40, 1, 0xC8, 0, 0x0D, 4])
            + b"".join(bytes(p) for p in planes))


def decodes(name, path, want, *opts):
    rc, out = run("shot-decode", *opts, path, path + ".cap")
    got = open(path + ".cap", "rb").read() if rc == 0 else b""
    ok("shot-decode: " + name, rc == 0 and got == cap(want), out)


def refused(name, path, words, *opts, status=1):
    rc, out = run("shot-decode", *opts, path, path + ".cap")
    ok("shot-decode refuses " + name,
       rc == status and all(w in out for w in words), "%d %s" % (rc, out))


# ------------------------------------------------------------------
# shot-decode

rgb_png("rgb.png", PATTERN)
decodes("RGB, every filter", "rgb.png", PATTERN)
rc, out = run("shot-decode", "rgb.png", "x.cap")
ok("shot-decode: reports the scale and colours",
   "scale 1 x 1" in out and "#AD0000 -> 4" in out and "#535353 -> 8" in out,
   out)
rgb_png("big.png", PATTERN, sx=2, sy=2, alpha=True)
decodes("RGBA, opaque, scaled 2 x 2", "big.png", PATTERN)
rgb_png("wide.png", PATTERN, sx=2, sy=1)
decodes("scaled 2 x 1", "wide.png", PATTERN)
rgb_png("deep.png", PATTERN, depth=16)
decodes("16 bits a sample", "deep.png", PATTERN)
palette_png("pal8.png", PATTERN, 8)
decodes("palette, 8 bits", "pal8.png", PATTERN)
palette_png("pal4.png", PATTERN, 4)
decodes("palette, 4 bits", "pal4.png", PATTERN)
grey = screen(lambda x, y: [0, 8, 7, 15][(x + y) % 4])
png("grey.png", 320, 200, 0, 8,
    [bytes([0, 0x55, 0xAA, 0xFF][(x + y) % 4] for x in range(320))
     for y in range(200)], 1)
decodes("grey, 8 bits", "grey.png", grey)

rgb_png("odd.png", [row + [0] for row in PATTERN])
refused("a size that is no whole multiple", "odd.png",
        ["321 x 200 is not a whole multiple"])
blocky = [list(row) for row in PATTERN]
rgb_png("blur.png", blocky, sx=2, sy=2)
data = bytearray(open("blur.png", "rb").read())
# a smoothed screenshot: one sample of one block differs
lines = []
for y in range(400):
    line = bytearray()
    for x in range(640):
        c = OFF[PATTERN[y // 2][x // 2]]
        if (x, y) == (21, 11):
            c = (0x40, 0x40, 0x40)
        line += bytes(c)
    lines.append(bytes(line))
png("blur.png", 640, 400, 2, 8, lines, 3)
refused("a block of two colours", "blur.png",
        ["screen pixel (10,5) is not one colour", "(21,11) is #404040"])
odd = [list(row) for row in PATTERN]
pal = OFF + [(0x31, 0x30, 0x52)]
odd[86][20] = 16
rgb_png("noega.png", odd, pal=pal)
refused("a colour that is no EGA colour", "noega.png",
        ["screen pixel (20,86) is #313052, which is no EGA colour"])
nine = OFF[:4] + [(0xAA + 9, 0, 0)] + OFF[5:]
rgb_png("nine.png", PATTERN, pal=nine)
refused("a colour 9 levels off", "nine.png", ["#B30000", "within 8"])
decodes("a colour 9 levels off, with --tolerance 9", "nine.png", PATTERN,
        "--tolerance", "9")
refused("a tolerance over 42", "rgb.png", [], "--tolerance", "43", status=2)
lines = [bytes(c for x in range(320) for c in OFF[PATTERN[y][x]] + (
    (128,) if (x, y) == (3, 4) else (255,))) for y in range(200)]
png("alpha.png", 320, 200, 6, 8, lines, 4)
refused("a translucent pixel", "alpha.png", ["(3,4) is not opaque"])
rgb_png("inter.png", PATTERN, interlace=1)
refused("an interlaced file", "inter.png", ["interlaced"])
rgb_png("crc.png", PATTERN, crc_ok=False)
refused("a bad CRC", "crc.png", ["bad CRC"])
rgb_png("cut.png", PATTERN, cut=True)
refused("a file cut short", "cut.png", ["cut"])
open("text.png", "w").write("not a png")
refused("a file that is no PNG", "text.png", ["not a PNG file"])
refused("a missing file", "missing.png", ["No such file"])

# ------------------------------------------------------------------
# cap-diff

def write(path, pix):
    open(path, "wb").write(cap(pix))


def game(pix_fn, top=8):
    """A screen whose game area (from line top) is pix_fn(x, y) in AGI
    pixels, the rest black."""
    return screen(lambda x, y: pix_fn(x // 2, y - top)
                  if top <= y < top + 168 else 0)


def cd(*args):
    return run("cap-diff", *args)


A = game(lambda x, y: (x + y) % 16)
write("a.cap", A)
write("a2.cap", A)
rc, out = cd("a.cap", "a2.cap")
ok("cap-diff: the same screen", rc == 0 and out == "", out)
B = [list(r) for r in A]
for x in range(20, 30):
    B[50][x] = 15
B[60][300] = 1
write("b.cap", B)
rc, out = cd("a.cap", "b.cap")
lines = out.splitlines()
ok("cap-diff: differences, by runs", rc == 1 and lines[0] ==
   "screen: 11 pixels differ, x 20-300, y 50-60"
   and "y 60, x 300-300: %d -> 1" % A[60][300] in lines, out)
rc, out = cd("--max", "1", "a.cap", "b.cap")
ok("cap-diff: --max", rc == 1 and len(out.splitlines()) == 3
   and "... " in out.splitlines()[-1], out)
rc, out = cd("--game", "a.cap", "b.cap")
ok("cap-diff: --game in AGI pixels", rc == 2 and
   "screen pixels (300,60) and (301,60) differ" in out, out)
C = [list(r) for r in A]
C[50][20] = C[50][21] = 15
write("c.cap", C)
rc, out = cd("--game", "a.cap", "c.cap")
ok("cap-diff: --game difference", rc == 1 and out.splitlines()[0] ==
   "game: 1 pixels differ, x 10-10, y 42-42", out)
low = game(lambda x, y: (x + y) % 16, top=16)
write("low.cap", low)
rc, out = cd("--game", "--top-a", "16", "low.cap", "a.cap")
ok("cap-diff: --top-a", rc == 0, out)
rc, out = cd("--game", "--top-b", "16", "a.cap", "low.cap")
ok("cap-diff: --top-b", rc == 0, out)
rc, out = cd("low.cap", "a.cap")
ok("cap-diff: a lower game area differs", rc == 1, out)
rc, out = cd("--shift-a", "8", "low.cap", "a.cap")
ok("cap-diff: --shift-a", rc == 0, out)
rgb_png("low.png", low)
rc, out = cd("--game", "--top-a", "16", "low.png", "a.cap")
ok("cap-diff: a screenshot as A", rc == 0, out)


def dump(vis, pri):
    def sec(tag, data):
        return tag + len(data).to_bytes(4, "little") + data
    return (b"AGI16DMP" + (1).to_bytes(2, "little") + (7).to_bytes(4, "little")
            + sec(b"VIS ", bytes(vis)) + sec(b"PRI ", bytes(pri))
            + sec(b"VARS", bytes(256)) + sec(b"FLAG", bytes(32)))


vis = [(x + y) % 16 for y in range(168) for x in range(160)]
pri = [4 + (y // 12) % 12 for y in range(168) for x in range(160)]
open("d.dmp", "wb").write(dump(vis, pri))
rc, out = cd("a.cap", "vis:d.dmp")
ok("cap-diff: vis:DUMP", rc == 0, out)
write("p.cap", game(lambda x, y: pri[y * 160 + x]))
rc, out = cd("p.cap", "pri:d.dmp@7")
ok("cap-diff: pri:DUMP@N", rc == 0, out)
mapfile = os.path.join(top, "tests", "expect", "pics", "plines.map")
sys.path.insert(0, os.path.join(top, "scripts"))
sys.dont_write_bytecode = True
import picmap  # noqa: E402
mv, mp = picmap.read_map(mapfile)
write("mv.cap", game(lambda x, y: mv[y][x]))
write("mp.cap", game(lambda x, y: mp[y][x]))
rc, out = cd("mv.cap", "mapvis:" + mapfile)
ok("cap-diff: mapvis:MAP", rc == 0, out)
rc, out = cd("--game", "mp.cap", "mappri:" + mapfile)
ok("cap-diff: mappri:MAP", rc == 0, out)
rc, out = cd("mv.cap", "mappri:" + mapfile)
ok("cap-diff: a map's planes differ", rc == 1, out)

rc, out = cd("--png", "img", "a.cap", "b.cap")
sizes = {}
for n in ("a", "b", "diff", "mask"):
    try:
        d = open("img-%s.png" % n, "rb").read()
        sizes[n] = struct.unpack(">II", d[16:24])
    except OSError:
        sizes[n] = None
ok("cap-diff: --png", rc == 1 and all(s == (640, 400)
                                      for s in sizes.values()), str(sizes))
rc, out = cd("--game", "--png", "one", "--scale", "1", "a.cap")
d = open("one-a.png", "rb").read() if rc == 0 else b"\0" * 24
ok("cap-diff: --png with one screen, --game",
   rc == 0 and struct.unpack(">II", d[16:24]) == (320, 168), out)
for name, args in (("--top-a without --game", ("--top-a", "16", "a.cap",
                                               "a.cap")),
                   ("--shift-a with --game", ("--game", "--shift-a", "8",
                                              "a.cap", "a.cap")),
                   ("one screen without --png", ("a.cap",)),
                   ("a bad number", ("--max", "x", "a.cap", "a.cap")),
                   ("a game area off the screen", ("--game", "--top-a", "33",
                                                   "a.cap", "a.cap")),
                   ("an unknown option", ("--nope", "a.cap", "a.cap"))):
    rc, out = cd(*args)
    ok("cap-diff refuses " + name, rc == 2, out)
open("short.cap", "wb").write(cap(A)[:-1])
rc, out = cd("short.cap", "a.cap")
ok("cap-diff refuses a short capture", rc == 2 and "32015 bytes" in out, out)
rc, out = cd("a.cap", "vis:missing.dmp")
ok("cap-diff refuses a missing dump", rc == 2, out)

# ------------------------------------------------------------------
# oracle-shots and oracle-compare: arguments, before any interpreter

os.mkdir("game")
for name, text in (("order", "100 key a\n50 key b\n"),
                   ("action", "100 type a\n"),
                   ("shotname", "100 shot ../x\n"),
                   ("twice", "100 shot a\n200 shot a\n"),
                   ("key", "100 key a;b\n")):
    open(name + ".txt", "w").write(text)
    rc, out = run("oracle-shots", "scummvm", "game", "out-" + name,
                  name + ".txt")
    ok("oracle-shots refuses a script: " + name,
       rc == 2 and "oracle-shots: " + name + ".txt" in out, out)
open("good.txt", "w").write("# a comment\n\n100 key Return\n200 shot a\n")
rc, out = run("oracle-shots", "scummvm", "game", "out", "good.txt")
ok("oracle-shots needs a display", rc == 2 and "no X display" in out, out)
ok("oracle-shots wrote nothing", not os.path.exists("out"))
rc, out = run("oracle-shots", "scummvm", "nogame", "out", "good.txt")
ok("oracle-shots refuses a missing game", rc == 2, out)
os.mkdir("exists")
rc, out = run("oracle-shots", "scummvm", "game", "exists", "good.txt")
ok("oracle-shots refuses an existing OUTDIR", rc == 2, out)
rc, out = run("oracle-shots", "dosbox", "game", "out", "good.txt",
              "SIERRA & DEL *.*")
ok("oracle-shots refuses a bad DOS command", rc == 2, out)
rc, out = run("oracle-shots", "mame", "game", "out", "good.txt")
ok("oracle-shots refuses an unknown interpreter", rc == 2, out)
open("agi16.exe", "wb").write(b"MZ")
rc, out = run("oracle-compare", "--only", "nosuch", "agi16.exe", "oc",
              "scummvm")
ok("oracle-compare refuses an unknown scenario",
   rc == 2 and "no scenario nosuch" in out, out)
rc, out = run("oracle-compare", "--top", "7", "agi16.exe", "oc", "scummvm")
ok("oracle-compare refuses --top 7", rc == 2, out)
rc, out = run("oracle-compare", "agi16.exe", "oc", "sierra", "nodir",
              "SIERRA")
ok("oracle-compare refuses a missing interpreter directory", rc == 2, out)
rc, out = run("oracle-compare", "--only", "hello", "agi16.exe", "oc",
              "agi16")
ok("oracle-compare needs a display", rc == 2 and "no X display" in out
   and not os.path.exists("oc"), out)

print("oracle: %d passed, %d failed" % (passed, failed))
sys.exit(1 if failed else 0)
PY
rc=$?
if [ -e "$top/scripts/__pycache__" ]; then
    echo "FAIL: scripts/__pycache__ was written"
    rc=1
fi
exit $rc

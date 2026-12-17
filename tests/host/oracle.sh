#!/bin/sh
#
# The oracle tools (docs/ORACLES.md): scripts/shot-decode must decode
# screenshots in every PNG form an interpreter may save (colour types,
# bit depths, filters, whole-number scales, palettes a few levels off the
# EGA's) into the same capture, and refuse anything it cannot decode
# exactly, naming the pixel; scripts/cap-diff must compare captures,
# screenshots, dumps and maps, whole or by game area, with the oracle's
# game area elsewhere or its screen moved up or down, never hiding what is
# moved off the screen; scripts/oracle-shots and scripts/oracle-compare
# must reject bad arguments before starting anything, stop on a failed
# xdotool call, and report an incomplete comparison as an ERROR, never
# as a MATCH or a DIFFER. The screenshots, captures and dumps are built
# here, without the scripts' own code; the interpreter, DOSBox-X, xdotool
# and ImageMagick are replaced by fakes. Run by `make check`.

set -u

top=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/agi16-oracle.XXXXXX")
trap 'rm -rf "$work"' EXIT

python3 -I - "$top" "$work" <<'PY'
import hashlib, importlib.machinery, importlib.util, os, struct, subprocess, sys, zlib

top, work = sys.argv[1], sys.argv[2]
os.chdir(work)
sys.dont_write_bytecode = True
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
# transparency is checked at the image's own depth: alpha 0xFF00 is not
# opaque, though its high byte is 255
lines = []
for y in range(200):
    line = bytearray()
    for x in range(320):
        for v in OFF[PATTERN[y][x]]:
            line += bytes([v, v])
        line += b"\xff\x00" if (x, y) == (3, 4) else b"\xff\xff"
    lines.append(bytes(line))
png("alpha16.png", 320, 200, 6, 16, lines, 8)
refused("16-bit alpha 0xFF00", "alpha16.png", ["(3,4) is not opaque"])
rgb_png("alpha16ok.png", PATTERN, alpha=True, depth=16)
decodes("RGBA, 16 bits, opaque", "alpha16ok.png", PATTERN)
# tRNS: a grey or RGB image's transparent colour, at its own depth
red = OFF[4]
rgb_png("trns.png", PATTERN, trns=b"".join(bytes([0, v]) for v in red))
refused("an RGB tRNS colour that is used", "trns.png", ["is not opaque"])
rgb_png("trnsun.png", PATTERN, trns=b"\x00\x01\x00\x02\x00\x03")
decodes("an RGB tRNS colour that is not used", "trnsun.png", PATTERN)
rgb_png("trns16.png", PATTERN, depth=16,
        trns=b"".join(bytes([v, v ^ 1]) for v in red))
decodes("a 16-bit tRNS colour differing in its low bytes", "trns16.png",
        PATTERN)
png("greytrns.png", 320, 200, 0, 8,
    [bytes([0, 0x55, 0xAA, 0xFF][(x + y) % 4] for x in range(320))
     for y in range(200)], 1, trns=b"\x00\x55")
refused("a grey tRNS level that is used", "greytrns.png", ["is not opaque"])
rgb_png("trnsbad.png", PATTERN, trns=b"\x00\x01")
refused("an RGB tRNS chunk of the wrong size", "trnsbad.png",
        ["tRNS chunk of 2 bytes"])
rgb_png("trnsrgba.png", PATTERN, alpha=True, trns=b"\x00\x01")
refused("a tRNS chunk with alpha", "trnsrgba.png", ["tRNS chunk with colour"])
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


def game(pix_fn, top=0):
    """A screen whose game area (from line top: 0, agi16's, by default)
    is pix_fn(x, y) in AGI pixels, the rest black."""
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
   "screen: 9 pixels differ, x 20-300, y 50-60"   # 2 already 15
   and "y 60, x 300-300: %d -> 1" % A[60][300] in lines, out)
rc, out = cd("--max", "1", "a.cap", "b.cap")
ok("cap-diff: --max", rc == 1 and len(out.splitlines()) == 3
   and "... " in out.splitlines()[-1], out)
rc, out = cd("--game", "a.cap", "b.cap")
ok("cap-diff: --game, not whole AGI pixels: status 3", rc == 3 and
   "screen pixels (300,60) and (301,60) differ" in out, out)
C = [list(r) for r in A]
C[50][20] = C[50][21] = 15
write("c.cap", C)
rc, out = cd("--game", "a.cap", "c.cap")
ok("cap-diff: --game difference", rc == 1 and out.splitlines()[0] ==
   "game: 1 pixels differ, x 10-10, y 50-50", out)
low = game(lambda x, y: (x + y) % 16, top=16)
write("low.cap", low)
rc, out = cd("--game", "--top-a", "16", "low.cap", "a.cap")
ok("cap-diff: --top-a", rc == 0, out)
rc, out = cd("--game", "--top-b", "16", "a.cap", "low.cap")
ok("cap-diff: --top-b", rc == 0, out)
rc, out = cd("low.cap", "a.cap")
ok("cap-diff: a lower game area differs", rc == 1, out)
rc, out = cd("--shift-a", "16", "low.cap", "a.cap")
ok("cap-diff: --shift-a", rc == 0, out)
# what is moved off the screen must be black, or it is a difference
clip = [list(r) for r in low]
for x in range(4, 9):
    clip[2][x] = 14
write("clip.cap", clip)
rc, out = cd("--shift-a", "16", "clip.cap", "a.cap")
ok("cap-diff: --shift-a, non-black lines moved off", rc == 1 and
   out.splitlines() == ["screen: 5 pixels of A moved off the screen are "
                        "not black, x 4-8, y 2-2"], out)
high = game(lambda x, y: (x + y) % 16, top=4)
write("high.cap", high)
rc, out = cd("--shift-a", "-4", "a.cap", "high.cap")
ok("cap-diff: --shift-a, negative (A moved down)", rc == 0, out)
rc, out = cd("--game", "--top-a", "4", "high.cap", "a.cap")
ok("cap-diff: --top-a 4", rc == 0, out)
hclip = [list(r) for r in A]
hclip[198][100] = 9
write("hclip.cap", hclip)
rc, out = cd("--shift-a", "-4", "hclip.cap", "high.cap")
ok("cap-diff: --shift-a negative, non-black lines moved off the bottom",
   rc == 1 and "1 pixels of A moved off the screen are not black, x 100-100,"
   " y 198-198" in out, out)
rc, out = cd("high.cap", "a.cap")
ok("cap-diff: without --shift-a nothing is moved", rc == 1, out)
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
                   ("--shift-a 33", ("--shift-a", "33", "a.cap", "a.cap")),
                   ("--shift-a -33", ("--shift-a", "-33", "a.cap", "a.cap")),
                   ("--top-a -1", ("--game", "--top-a", "-1", "a.cap",
                                   "a.cap")),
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
rc, out = run("oracle-compare", "--top", "33", "agi16.exe", "oc", "scummvm")
ok("oracle-compare refuses --top 33", rc == 2 and "0 to 32" in out, out)
rc, out = run("oracle-compare", "agi16.exe", "oc", "sierra", "nodir",
              "SIERRA")
ok("oracle-compare refuses a missing interpreter directory", rc == 2, out)
rc, out = run("oracle-compare", "--only", "hello", "agi16.exe", "oc",
              "agi16")
ok("oracle-compare needs a display", rc == 2 and "no X display" in out
   and not os.path.exists("oc"), out)

# ------------------------------------------------------------------
# fakes: an interpreter, DOSBox-X, xdotool and ImageMagick's import,
# behaving as FAKE_XDO says

os.mkdir("bin")
FAKES = {
    "scummvm": """#!/bin/sh
case "$1" in
--version)
    [ "$FAKE_XDO" = version ] && { echo "boom" >&2; exit 1; }
    echo "ScummVM fake"; exit 0 ;;
esac
exec sleep 30
""",
    "import": """#!/bin/sh
case "$1" in -version) echo "Version: fake"; exit 0 ;; esac
for a; do last=$a; done
cp "$FAKE_PNG" "${last#png24:}"
""",
    "xdotool": """#!/bin/sh
case "$1" in
search)
    case "$FAKE_XDO" in
    nodisplay) echo "Error: Can't open display" >&2; exit 1 ;;
    badwindow)
        # the first search races with a window that goes away
        if [ ! -e "$FAKE_STATE" ]; then
            : > "$FAKE_STATE"
            echo "X Error of failed request:  BadWindow (invalid Window" \
                "parameter)" >&2
            exit 1
        fi ;;
    none) exit 1 ;;
    esac
    echo 42 ;;
windowfocus)
    [ "$FAKE_XDO" = focus ] && { echo "XGetInputFocus failed" >&2; exit 1; } ;;
getwindowgeometry) echo WINDOW=42; echo WIDTH=320; echo HEIGHT=200 ;;
key) [ "$FAKE_XDO" = key ] && { echo "no such key" >&2; exit 1; } ;;
esac
exit 0
""",
    "dosbox-x": """#!/bin/sh
# as the real one: --version starts with a blank line, and exits with 1
case "$1" in
--version)
    [ "$FAKE_XDO" = version ] && { echo "boom" >&2; exit 1; }
    echo; echo "DOSBox-X version fake"; exit 1 ;;
esac
# a DOS program's output: bytes that are not UTF-8
[ "$FAKE_XDO" = bytes ] && printf 'C:\\\\>\\377\\376\\n'
exit 3
""",
}
for name, text in FAKES.items():
    open("bin/" + name, "w").write(text)
    os.chmod("bin/" + name, 0o755)
rgb_png("fake.png", A)
FAKE_ENV = dict(os.environ, PATH=os.path.join(work, "bin") + ":"
                + os.environ["PATH"], DISPLAY=":fake",
                FAKE_PNG=os.path.join(work, "fake.png"))


def run_fake(xdo, tool, *args):
    r = subprocess.run((sys.executable, "-I", os.path.join(
        top, "scripts", tool)) + args, capture_output=True, text=True,
        env=dict(FAKE_ENV, FAKE_XDO=xdo))
    return r.returncode, r.stdout + r.stderr


def record(d):
    try:
        return open(os.path.join(d, "RUN.txt")).read()
    except OSError:
        return ""


open("shots.txt", "w").write("100 key Return\n200 shot a\n")
rc, out = run_fake("ok", "oracle-shots", "scummvm", "game", "os-ok",
                   "shots.txt")
ok("oracle-shots: a run with every call working", rc == 0 and
   os.path.exists("os-ok/a.png") and "action: 100 key Return"
   in record("os-ok") and "error:" not in record("os-ok"), out)
rc, out = subprocess.run(
    (sys.executable, "-I", os.path.join(top, "scripts", "oracle-shots"),
     "scummvm", "game", "os-badwin", "shots.txt"), capture_output=True,
    text=True, env=dict(FAKE_ENV, FAKE_XDO="badwindow",
                        FAKE_STATE=os.path.join(work, "badwin.state"))
    ).returncode, ""
ok("oracle-shots: a BadWindow while searching is waited out",
   rc == 0 and os.path.exists("badwin.state")
   and os.path.exists("os-badwin/a.png"), record("os-badwin"))
for xdo, words in (("nodisplay", "xdotool search --onlyvisible --pid"),
                   ("focus", "xdotool windowfocus --sync 42 failed"),
                   ("key", "xdotool key Return failed (status 1): no such key")):
    rc, out = run_fake(xdo, "oracle-shots", "scummvm", "game", "os-" + xdo,
                       "shots.txt")
    rec = record("os-" + xdo)
    ok("oracle-shots: a failed xdotool call stops the run: " + xdo,
       rc == 1 and "error: " + words in rec and words in out
       and not os.path.exists("os-%s/a.png" % xdo), out + rec)
# a version command that fails stops the run with its message, which
# is never recorded as the version
rc, out = run_fake("version", "oracle-shots", "scummvm", "game", "os-ver",
                   "shots.txt")
ok("oracle-shots: a failed version command",
   rc == 1 and "scummvm --version failed (status 1, no version line): "
   "boom" in out and not os.path.exists("os-ver"), out)
rc, out = run_fake("version", "oracle-shots", "dosbox", "game", "os-ver",
                   "shots.txt", "GO")
ok("oracle-shots: a DOSBox-X that exits 1 with no version line",
   rc == 1 and "dosbox-x --version failed (status 1, no version line): "
   "boom" in out and not os.path.exists("os-ver"), out)

# a DOSBox-X run: the version is its first line with text (DOSBox-X
# starts with a blank one, and exits with 1, which is accepted for it);
# this fake then exits at once, which is recorded
rc, out = run_fake("ok", "oracle-shots", "dosbox", "game", "os-dos",
                   "shots.txt", "GO")
rec = record("os-dos")
ok("oracle-shots: DOSBox-X's version, and an interpreter that exits",
   rc == 1 and "version: DOSBox-X version fake" in rec
   and "error: the interpreter exited with status 3" in rec, out + rec)

# DOSBox-X's log holds the DOS program's output, which need not be
# UTF-8: it is still read, and shown, not a traceback
rc, out = run_fake("bytes", "oracle-shots", "dosbox", "game", "os-bytes",
                   "shots.txt", "GO")
rec = record("os-bytes")
ok("oracle-shots: an interpreter log that is not UTF-8",
   rc == 1 and "Traceback" not in out and "C:\\>\ufffd\ufffd" in out
   and "error: the interpreter exited with status 3" in rec, out + rec)

# a window search that finds nothing is waited out, then reported
loader = importlib.machinery.SourceFileLoader(
    "oracle_shots", os.path.join(top, "scripts", "oracle-shots"))
shots = importlib.util.module_from_spec(
    importlib.util.spec_from_loader("oracle_shots", loader))
loader.exec_module(shots)
shots.WINDOW_WAIT = 0.3


class Proc:
    pid = 1

    def poll(self):
        return None


os.environ.update(FAKE_ENV, FAKE_XDO="none")
try:
    shots.run(Proc(), [], "nowhere")
    ok("oracle-shots: no window: an error", False)
except shots.RunError as e:
    ok("oracle-shots: no window: an error", "did not appear" in str(e),
       str(e))
os.environ["FAKE_XDO"] = "nodisplay"
try:
    shots.run(Proc(), [], "nowhere")
    ok("oracle-shots: a search error is not waited out", False)
except shots.RunError as e:
    ok("oracle-shots: a search error is not waited out",
       "Can't open display" in str(e), str(e))

# ------------------------------------------------------------------
# oracle-compare: each screenshot MATCH, DIFFER or ERROR

loader = importlib.machinery.SourceFileLoader(
    "oracle_compare", os.path.join(top, "scripts", "oracle-compare"))
oc = importlib.util.module_from_spec(
    importlib.util.spec_from_loader("oracle_compare", loader))
loader.exec_module(oc)
os.makedirs("oc-work")
os.makedirs("oc-shots")


def shot(name, pix):
    rgb_png(os.path.join("oc-shots", name + ".png"), pix)


def ref(n, v, cycle, pix):
    write(os.path.join("oc-work", oc.cap_name(n, v, cycle)), pix)


def judge(name, shotname, refs, top=0, scenario="ego"):
    result, lines = oc.compare("oc-work", "oc-shots", 0, scenario, shotname,
                               refs, top)
    return result, "\n".join(lines)


res, out = judge("none", "nope", ["cap:4"])
ok("oracle-compare: no screenshot is an ERROR",
   res == "ERROR" and "no screenshot" in out, out)
open("oc-shots/bad.png", "w").write("not a png")
res, out = judge("bad", "bad", ["cap:4"])
ok("oracle-compare: an undecodable screenshot is an ERROR",
   res == "ERROR" and "not decoded" in out and "not a PNG" in out, out)
shot("s", A)
res, out = judge("missing", "s", ["cap:4"])
ok("oracle-compare: a missing reference is an ERROR",
   res == "ERROR" and "no reference could be compared" in out
   and "missing (agi16 did not capture it)" in out, out)
open(os.path.join("oc-work", oc.cap_name(0, 0, 4)), "wb").write(b"short")
res, out = judge("corrupt", "s", ["cap:4"])
ok("oracle-compare: a corrupt reference is an ERROR, with its diagnostic",
   res == "ERROR" and "5 bytes, expected" in out, out)
res, out = judge("map", "s", ["mapvis:pics/nosuch.map"])
ok("oracle-compare: a missing map is an ERROR",
   res == "ERROR" and "nosuch.map: missing" in out, out)
ref(0, 0, 4, A)
res, out = judge("match", "s", ["cap:4"])
ok("oracle-compare: MATCH", res == "MATCH" and
   "game area MATCH; whole screen MATCH" in out, out)
ref(0, 0, 5, B)
res, out = judge("partial", "s", ["cap:5", "cap:4"])
ok("oracle-compare: a later reference that matches is found",
   res == "MATCH" and "MATCH cap:4" in out, out)
open(os.path.join("oc-work", oc.cap_name(0, 0, 6)), "wb").write(b"short")
res, out = judge("some", "s", ["cap:6", "cap:4"])
ok("oracle-compare: a bad reference beside a match is still an ERROR",
   res == "ERROR" and "some references could not be compared" in out
   and "MATCH cap:4" in out, out)

# text over the game area: only the whole screen is compared
T = [list(r) for r in A]
T[60][300] = 1
shot("t", T)
ref(0, 0, 7, T)
res, out = judge("text", "t", ["cap:7"])
ok("oracle-compare: text over the game area, whole screen MATCH",
   res == "MATCH" and "game area (text over it); whole screen MATCH" in out,
   out)
res, out = judge("textdiffer", "t", ["cap:4"])
ok("oracle-compare: text over the game area, whole screen DIFFER",
   res == "DIFFER" and "whole screen DIFFER (screen: 1 pixels differ" in out
   and os.path.exists("oc-shots/t-screen-diff.png"), out)

# every variant is tried: a game-area match whose whole screen differs
# loses to a later variant that matches both
W = [list(r) for r in A]
for x in range(10):
    W[190][x] = 15
shot("w", A)
ref(0, 0, 4, A)
write(os.path.join("oc-work", oc.cap_name(0, 0, 4)), W)
write(os.path.join("oc-work", oc.cap_name(0, 1, 5)), A)
write(os.path.join("oc-work", oc.cap_name(0, 2, 6)), W)
res, out = judge("variants", "w", ["cap:4"], scenario="quit")
ok("oracle-compare: the variant matching the whole screen is chosen",
   res == "MATCH" and "MATCH cap:5/1" in out, out)
write(os.path.join("oc-work", oc.cap_name(0, 1, 5)), W)
res, out = judge("variants differ", "w", ["cap:4"], scenario="quit")
ok("oracle-compare: a game-area match alone is a DIFFER",
   res == "DIFFER" and "game area MATCH; whole screen DIFFER" in out, out)

# the closest reference is named, and the images written
C2 = [list(r) for r in A]
for x in range(0, 40):
    C2[100][x] = (C2[100][x] + 1) % 16
write(os.path.join("oc-work", oc.cap_name(0, 0, 8)), C2)
write(os.path.join("oc-work", oc.cap_name(0, 0, 9)), C)
shot("c", A)
res, out = judge("closest", "c", ["cap:8", "cap:9"])
ok("oracle-compare: DIFFER names the closest reference",
   res == "DIFFER" and "closest cap:9" in out
   and os.path.exists("oc-shots/c-game-diff.png"), out)

# a game area 4 lines below agi16's (--top 4), and one at 16 with
# something moved off the screen
shot("hi", high)
ref(0, 0, 4, A)
write(os.path.join("oc-work", oc.cap_name(0, 0, 4)), A)
res, out = judge("top 4", "hi", ["cap:4"], top=4)
ok("oracle-compare: --top 4", res == "MATCH" and "moved up 4 lines" in out
   and "whole screen as drawn, for the record: screen:" in out, out)
shot("clip", clip)
res, out = judge("clipped", "clip", ["cap:4"], top=16)
ok("oracle-compare: content moved off the screen is a DIFFER",
   res == "DIFFER" and "moved off the screen are not black" in out, out)

# agi16's runs: a DOSBox-X that fails is reported
os.environ["PATH"] = FAKE_ENV["PATH"]
os.makedirs("oc-run")
errors = oc.run_agi16("oc-run", "agi16.exe", ["hello"])
ok("oracle-compare: a failed DOSBox-X run is reported",
   any("DOSBox-X exited with status 3" in e for e in errors)
   and any("no output" in e for e in errors), "\n".join(errors))

# a whole run that cannot compare anything: ERROR, status 1, REPORT.txt
rc, out = run_fake("nodisplay", "oracle-compare", "--only", "qpri0",
                   "agi16.exe", "oc-all", "scummvm")
rep = open("oc-all/REPORT.txt").read() if os.path.exists(
    "oc-all/REPORT.txt") else ""
ok("oracle-compare: an incomplete run exits 1 and writes its report",
   rc == 1 and "DOSBox-X exited with status 3" in rep
   and "ERROR oracle run (status 1)" in rep and "Can't open display" in rep
   and "pri: ERROR no screenshot" in rep
   and rep.rstrip().endswith("0 MATCH, 0 DIFFER, 1 ERROR"), out + rep)

# ------------------------------------------------------------------
# oracle-record: the provenance record of a finished run, hashes only

def outdir(d, b_interp="1" * 64):
    os.makedirs(os.path.join(d, "work"))
    open(os.path.join(d, "work", "agi16.exe"), "wb").write(b"MZexe")
    open(os.path.join(d, "REPORT.txt"), "w").write(
        "oracle: dosbox (SIERRA)\nsee %s/a/pri.png\n1 MATCH, 0 DIFFER, "
        "0 ERROR\n" % os.path.abspath(d))
    for name, ih in (("a", "1" * 64), ("b", b_interp)):
        open(os.path.join(d, name + ".script"), "w").write("2500 shot pri\n")
        os.mkdir(os.path.join(d, name))
        open(os.path.join(d, name, "RUN.txt"), "w").write(
            "interpreter: dosbox\nversion: X 1\ncommand: SIERRA\n"
            "date: 2026-12-16\ngame: %s/work/%s\nfile: %s LOGDIR\n"
            "interp: %s/secret/SQ2\ninterp-file: %s AGI\n"
            "action: 2500 shot pri\n"
            % (os.path.abspath(d), name, "2" * 64, os.path.expanduser("~"),
               ih))


COMMIT = "f" * 40
outdir("rec")
rc, out = run("oracle-record", "--run-by", "A Person", "--commit", COMMIT,
              "--note", "a note", "rec")
exe_sha = hashlib.sha256(b"MZexe").hexdigest()
ok("oracle-record: a record", rc == 0
   and "run-by: A Person\ncommit: " + COMMIT in out
   and "note: a note" in out and "agi16.exe: " + exe_sha in out
   and out.count("interp-file: " + "1" * 64 + " AGI") == 1
   and "scenario: a\n  file: " + "2" * 64 + " LOGDIR\n  action: 2500 shot "
   "pri\nscenario: b" in out and "  see OUTDIR/a/pri.png" in out
   and "version: X 1" in out, out)
ok("oracle-record: no path in the record",
   os.path.abspath("rec") not in out and "secret" not in out
   and os.path.expanduser("~") + "/" not in out, out)
outdir("rec-differ", b_interp="3" * 64)
rc, out = run("oracle-record", "--run-by", "A", "--commit", COMMIT,
              "rec-differ")
ok("oracle-record refuses interpreter files that differ",
   rc == 1 and "interpreter files differ" in out, out)
outdir("rec-norun")
os.remove(os.path.join("rec-norun", "b", "RUN.txt"))
rc, out = run("oracle-record", "--run-by", "A", "--commit", COMMIT,
              "rec-norun")
ok("oracle-record refuses a scenario with no RUN.txt",
   rc == 1 and "RUN.txt: missing" in out, out)
for name, args in (("a short commit", ("--run-by", "A", "--commit", "abc",
                                       "rec")),
                   ("no --run-by", ("--commit", COMMIT, "rec")),
                   ("an empty --run-by", ("--run-by", " ", "--commit",
                                          COMMIT, "rec"))):
    rc, out = run("oracle-record", *args)
    ok("oracle-record refuses " + name, rc == 2, out)

print("oracle: %d passed, %d failed" % (passed, failed))
sys.exit(1 if failed else 0)
PY
rc=$?
if [ -e "$top/scripts/__pycache__" ]; then
    echo "FAIL: scripts/__pycache__ was written"
    rc=1
fi
exit $rc

"""Read and write framebuffer captures (docs/ARCHITECTURE.md,
"Framebuffer captures"), and decode screenshots of an oracle
interpreter into them, for scripts/shot-decode and scripts/cap-diff.

A capture is held here as 200 rows of 320 EGA colour numbers (0-15),
one per screen pixel of mode 0Dh.

The screenshot decoder reads PNG files itself (zlib only, no imaging
library), so that it is the same everywhere the tests run. It accepts a
screenshot of the whole 320 x 200 screen, or of it scaled by whole
numbers (for example 640 x 400): every scaled block must be one colour,
and every colour must be within a tolerance of one of the 16 EGA
colours. Anything else (a filtered or aspect-corrected screenshot, a
window border, a mouse pointer in a colour that is no EGA colour) is
refused, naming where, rather than guessed at.

This is a host-side test module. It is not part of agi16.exe.
"""

import struct
import zlib

SW, SH = 320, 200           # mode 0Dh
W, H = 160, 168             # the game area, in AGI pixels
TOP = 0                     # its first screen line in agi16 (src/gfx.h)
PLANE = 8000
HEADER = b"AGI16CAP" + bytes([1, 0, 0x40, 0x01, 0xC8, 0x00, 0x0D, 4])

# The EGA's default 16 colours, as (r, g, b)
EGA = [(0x00, 0x00, 0x00), (0x00, 0x00, 0xAA), (0x00, 0xAA, 0x00),
       (0x00, 0xAA, 0xAA), (0xAA, 0x00, 0x00), (0xAA, 0x00, 0xAA),
       (0xAA, 0x55, 0x00), (0xAA, 0xAA, 0xAA), (0x55, 0x55, 0x55),
       (0x55, 0x55, 0xFF), (0x55, 0xFF, 0x55), (0x55, 0xFF, 0xFF),
       (0xFF, 0x55, 0x55), (0xFF, 0x55, 0xFF), (0xFF, 0xFF, 0x55),
       (0xFF, 0xFF, 0xFF)]


class CapError(Exception):
    pass


# ------------------------------------------------------------------
# captures

def read_cap(path):
    """A capture file's pixels: SH rows of SW colour numbers."""
    try:
        data = open(path, "rb").read()
    except OSError as e:
        raise CapError("%s: %s" % (path, e.strerror))
    if len(data) != len(HEADER) + 4 * PLANE:
        raise CapError("%s: %d bytes, expected %d"
                       % (path, len(data), len(HEADER) + 4 * PLANE))
    if data[:len(HEADER)] != HEADER:
        raise CapError("%s: bad header %s"
                       % (path, data[:len(HEADER)].hex()))
    planes = [data[len(HEADER) + p * PLANE:len(HEADER) + (p + 1) * PLANE]
              for p in range(4)]
    pixels = []
    for line in range(SH):
        row = []
        for x in range(SW):
            i, bit = line * 40 + x // 8, 0x80 >> (x % 8)
            row.append(sum(1 << p for p in range(4) if planes[p][i] & bit))
        pixels.append(row)
    return pixels


def cap_bytes(pixels):
    """The capture file holding pixels (SH rows of SW colour numbers)."""
    out = [bytearray(PLANE) for _ in range(4)]
    for line in range(SH):
        for x in range(SW):
            c = pixels[line][x]
            for p in range(4):
                if c >> p & 1:
                    out[p][line * 40 + x // 8] |= 0x80 >> (x % 8)
    return HEADER + b"".join(bytes(p) for p in out)


# ------------------------------------------------------------------
# PNG

PNG_SIG = b"\x89PNG\r\n\x1a\n"
# colour type: samples per pixel
CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


def read_png(path):
    """A PNG file's pixels: (width, height, rows of (r, g, b)). Any
    standard non-interlaced PNG; transparency (alpha, or a tRNS chunk)
    is refused unless every pixel is opaque, since a translucent pixel
    has no one colour."""
    try:
        data = open(path, "rb").read()
    except OSError as e:
        raise CapError("%s: %s" % (path, e.strerror))
    if data[:8] != PNG_SIG:
        raise CapError("%s: not a PNG file" % path)
    pos, chunks = 8, []
    while True:
        if pos + 12 > len(data):
            raise CapError("%s: cut off (no IEND chunk)" % path)
        n, = struct.unpack(">I", data[pos:pos + 4])
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + n]
        if len(body) != n or pos + 12 + n > len(data):
            raise CapError("%s: chunk %r is cut off" % (path, kind))
        crc, = struct.unpack(">I", data[pos + 8 + n:pos + 12 + n])
        if zlib.crc32(kind + body) & 0xFFFFFFFF != crc:
            raise CapError("%s: chunk %r has a bad CRC" % (path, kind))
        chunks.append((kind, body))
        pos += 12 + n
        if kind == b"IEND":
            break
    if chunks[0][0] != b"IHDR" or len(chunks[0][1]) != 13:
        raise CapError("%s: no IHDR chunk first" % path)
    w, h, depth, ctype, comp, filt, interlace = struct.unpack(
        ">IIBBBBB", chunks[0][1])
    if ctype not in CHANNELS or comp != 0 or filt != 0:
        raise CapError("%s: unknown colour type %d or method" % (path, ctype))
    if interlace != 0:
        raise CapError("%s: interlaced PNG files are not read" % path)
    if depth not in ((1, 2, 4, 8) if ctype == 3 else
                     (1, 2, 4, 8, 16) if ctype == 0 else (8, 16)):
        raise CapError("%s: bit depth %d with colour type %d"
                       % (path, depth, ctype))
    if w == 0 or h == 0:
        raise CapError("%s: empty image" % path)
    palette, trns = None, None
    for kind, body in chunks:
        if kind == b"PLTE":
            palette = [tuple(body[i:i + 3]) for i in range(0, len(body), 3)]
        elif kind == b"tRNS":
            trns = body
    if ctype == 3 and palette is None:
        raise CapError("%s: a palette image with no PLTE chunk" % path)
    try:
        raw = zlib.decompress(b"".join(b for k, b in chunks if k == b"IDAT"))
    except zlib.error as e:
        raise CapError("%s: bad image data (%s)" % (path, e))

    channels = CHANNELS[ctype]
    bpp = max(1, channels * depth // 8)           # bytes, for filtering
    stride = (w * channels * depth + 7) // 8
    if len(raw) != h * (stride + 1):
        raise CapError("%s: image data is %d bytes, expected %d"
                       % (path, len(raw), h * (stride + 1)))
    rows, prev = [], bytearray(stride)
    for y in range(h):
        f = raw[y * (stride + 1)]
        line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        if f > 4:
            raise CapError("%s: row %d has filter %d" % (path, y, f))
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if f == 1:
                line[i] = (line[i] + a) & 0xFF
            elif f == 2:
                line[i] = (line[i] + b) & 0xFF
            elif f == 3:
                line[i] = (line[i] + (a + b) // 2) & 0xFF
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if pa <= pb and pa <= pc else b if pb <= pc else c
                line[i] = (line[i] + pred) & 0xFF
        prev = line
        rows.append(samples(path, line, w, channels, depth, ctype,
                            palette, trns, y))
    return w, h, rows


def samples(path, line, w, channels, depth, ctype, palette, trns, y):
    """One unfiltered row as (r, g, b) tuples. Transparency is checked
    at the image's own sample depth, before anything is reduced to 8
    bits: alpha must be its depth's maximum, and no pixel may be the
    tRNS colour (for grey and RGB) or a tRNS entry below 255 (for a
    palette)."""
    if depth == 16:
        vals = [line[i] << 8 | line[i + 1] for i in range(0, len(line), 2)]
    elif depth == 8:
        vals = list(line)
    else:
        per = 8 // depth
        mask = (1 << depth) - 1
        vals = [line[i // per] >> (8 - depth * (i % per + 1)) & mask
                for i in range(w * channels)]
    top = (1 << depth) - 1
    key = None
    if trns is not None and ctype in (0, 2):
        if len(trns) != 2 * channels:
            raise CapError("%s: a tRNS chunk of %d bytes for colour type %d"
                           % (path, len(trns), ctype))
        key = tuple(trns[i] << 8 | trns[i + 1] for i in range(0, len(trns), 2))
    elif trns is not None and ctype in (4, 6):
        raise CapError("%s: a tRNS chunk with colour type %d" % (path, ctype))

    def eight(v):
        """A grey or colour sample as 8 bits."""
        return v >> 8 if depth == 16 else v * 255 // top

    out = []
    for x in range(w):
        px = vals[x * channels:(x + 1) * channels]
        if ctype == 3:
            if px[0] >= len(palette):
                raise CapError("%s: (%d,%d) is palette entry %d of %d"
                               % (path, x, y, px[0], len(palette)))
            if trns is not None and px[0] < len(trns) and trns[px[0]] != 255:
                raise CapError("%s: (%d,%d) is not opaque" % (path, x, y))
            out.append(palette[px[0]])
            continue
        colour = px[:1] if ctype in (0, 4) else px[:3]
        if (ctype in (4, 6) and px[-1] != top) or \
                (key is not None and tuple(colour) == key):
            raise CapError("%s: (%d,%d) is not opaque" % (path, x, y))
        c = [eight(v) for v in colour]
        out.append((c[0], c[0], c[0]) if len(c) == 1 else tuple(c))
    return out


def write_png(path, rows, scale=1):
    """Write rows of (r, g, b) as an 8-bit RGB PNG, each pixel scale
    wide and high."""
    lines = []
    for row in rows:
        line = b"".join(bytes(c) * scale for c in row)
        lines += [b"\0" + line] * scale

    def chunk(kind, data):
        c = kind + data
        return (struct.pack(">I", len(data)) + c
                + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF))
    with open(path, "wb") as f:
        f.write(PNG_SIG
                + chunk(b"IHDR", struct.pack(">IIBBBBB", len(rows[0]) * scale,
                                             len(rows) * scale, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(b"".join(lines), 9))
                + chunk(b"IEND", b""))


# ------------------------------------------------------------------
# screenshots

def ega_colour(rgb, tolerance):
    """The EGA colour number of rgb, or None if no EGA colour is within
    tolerance in every channel (two never are, at any tolerance below
    43, half the distance between the EGA's levels)."""
    for n, c in enumerate(EGA):
        if all(abs(a - b) <= tolerance for a, b in zip(rgb, c)):
            return n
    return None


def decode_screenshot(path, tolerance=8):
    """A screenshot as capture pixels, with what was found:
    (pixels, {"scale": (sx, sy), "colours": {rgb: n}})."""
    if not 0 <= tolerance < 43:
        raise CapError("tolerance %d: it must be from 0 to 42" % tolerance)
    w, h, rows = read_png(path)
    if w % SW or h % SH:
        raise CapError("%s: %d x %d is not a whole multiple of %d x %d "
                       "(take the screenshot unscaled, or scaled by whole "
                       "numbers, with no aspect correction or border)"
                       % (path, w, h, SW, SH))
    sx, sy = w // SW, h // SH
    colours, pixels = {}, []
    for line in range(SH):
        row = []
        for x in range(SW):
            rgb = rows[line * sy][x * sx]
            for dy in range(sy):
                for dx in range(sx):
                    if rows[line * sy + dy][x * sx + dx] != rgb:
                        raise CapError(
                            "%s: the block of screen pixel (%d,%d) is not "
                            "one colour: (%d,%d) is %s, (%d,%d) is %s (a "
                            "filtered or smoothed screenshot?)"
                            % (path, x, line, x * sx, line * sy,
                               hexrgb(rgb), x * sx + dx, line * sy + dy,
                               hexrgb(rows[line * sy + dy][x * sx + dx])))
            if rgb not in colours:
                n = ega_colour(rgb, tolerance)
                if n is None:
                    raise CapError("%s: screen pixel (%d,%d) is %s, which "
                                   "is no EGA colour (within %d)"
                                   % (path, x, line, hexrgb(rgb), tolerance))
                colours[rgb] = n
            row.append(colours[rgb])
        pixels.append(row)
    return pixels, {"scale": (sx, sy), "colours": colours}


def hexrgb(rgb):
    return "#%02X%02X%02X" % rgb


# ------------------------------------------------------------------
# the game area

def game_area(pixels, top=TOP):
    """The game area of capture pixels, from screen line top, as H rows
    of W AGI colours; or None and the first screen pixel where an AGI
    pixel's two halves differ."""
    if not 0 <= top <= SH - H:
        raise CapError("a game area from line %d is off the screen" % top)
    out = []
    for y in range(H):
        row = []
        for x in range(W):
            a, b = pixels[top + y][2 * x], pixels[top + y][2 * x + 1]
            if a != b:
                return None, (2 * x, top + y)
            row.append(a)
        out.append(row)
    return out, None

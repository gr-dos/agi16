"""Read the expected picture maps (tests/expect/pics/README.md) and
agi16's logical dumps (src/debug.c, docs/ARCHITECTURE.md, "Logical
dumps"), for scripts/check-dump and scripts/check-captures.

This is a host-side test module. It is not part of agi16.exe.
"""

import re

W, H = 160, 168


class MapError(Exception):
    pass


def read_map(path):
    """The expected (visual, priority) planes: lists of H rows of W."""
    vis = [[None] * W for _ in range(H)]
    pri = [[None] * W for _ in range(H)]

    def put(x, y, v, p, where):
        if not (0 <= x < W and 0 <= y < H):
            raise MapError("%s: (%d,%d) is off the screen" % (where, x, y))
        if v is not None:
            vis[y][x] = v
        if p is not None:
            pri[y][x] = p

    def colour(s, where):
        if s == "-":
            return None
        n = int(s)
        if not 0 <= n <= 15:
            raise MapError("%s: %d is not a colour" % (where, n))
        return n

    nargs = {"fill": 2, "px": 4, "h": 5, "v": 5, "rect": 6}
    for i, line in enumerate(open(path), 1):
        where = "%s:%d" % (path, i)
        words = line.split("#")[0].split()
        if not words:
            continue
        op, args = words[0], words[1:]
        if nargs.get(op) != len(args):
            raise MapError("%s: bad line %r" % (where, line.strip()))
        try:
            nums = [int(a) for a in args[:-2]]
            v, p = colour(args[-2], where), colour(args[-1], where)
        except ValueError:
            raise MapError("%s: bad number in %r" % (where, line.strip()))
        if op == "fill":
            boxes = [(0, 0, W - 1, H - 1)]
        elif op == "px":
            boxes = [(nums[0], nums[1], nums[0], nums[1])]
        elif op == "h":
            boxes = [(nums[1], nums[0], nums[2], nums[0])]
        elif op == "v":
            boxes = [(nums[0], nums[1], nums[0], nums[2])]
        else:
            boxes = [tuple(nums)]
        for x0, y0, x1, y1 in boxes:
            if x0 > x1 or y0 > y1:
                raise MapError("%s: an empty run" % where)
            for y in range(y0, y1 + 1):
                for x in range(x0, x1 + 1):
                    put(x, y, v, p, where)
    for plane, name in ((vis, "visual"), (pri, "priority")):
        for y in range(H):
            for x in range(W):
                if plane[y][x] is None:
                    raise MapError("%s: the %s plane at (%d,%d) is never "
                                   "set" % (path, name, x, y))
    return vis, pri


# The sections format 1 requires, and their lengths (src/debug.c). Other
# tags are extensions, skipped by their lengths.
REQUIRED = {"VIS ": W * H, "PRI ": W * H, "VARS": 256, "FLAG": 32}


def parse_record(path, data, pos):
    """The record at data[pos:]: its cycle, its sections {tag: bytes},
    and where the next record starts. A section may appear only once,
    and the required ones must all be there, each with its length."""
    if len(data) - pos < 14 or data[pos:pos + 8] != b"AGI16DMP":
        raise MapError("%s: not a dump record at byte %d" % (path, pos))
    version = int.from_bytes(data[pos + 8:pos + 10], "little")
    if version != 1:
        raise MapError("%s: format %d, expected 1" % (path, version))
    cycle = int.from_bytes(data[pos + 10:pos + 14], "little")
    sections = {}
    pos += 14
    while pos < len(data) and data[pos:pos + 8] != b"AGI16DMP":
        if pos + 8 > len(data):
            raise MapError("%s: a section header is cut off" % path)
        tag = data[pos:pos + 4].decode("ascii", "replace")
        n = int.from_bytes(data[pos + 4:pos + 8], "little")
        if pos + 8 + n > len(data):
            raise MapError("%s: section %r is cut off" % (path, tag))
        if tag in sections:
            raise MapError("%s: section %r appears twice" % (path, tag))
        sections[tag] = data[pos + 8:pos + 8 + n]
        pos += 8 + n
    for tag, n in REQUIRED.items():
        if tag not in sections:
            raise MapError("%s: no %r section" % (path, tag))
        if len(sections[tag]) != n:
            raise MapError("%s: section %r has %d bytes, expected %d"
                           % (path, tag, len(sections[tag]), n))
    return cycle, sections, pos


def read_records(path):
    """Every record of a dump file, in order: [(cycle, sections)]."""
    data = open(path, "rb").read()
    if data[:8] != b"AGI16DMP":
        raise MapError("%s: not a dump" % path)
    records, pos = [], 0
    while pos < len(data):
        cycle, sections, pos = parse_record(path, data, pos)
        records.append((cycle, sections))
    return records


def read_dump(path):
    """A dump's cycle and its sections, {tag: bytes}. A file may hold
    several records (the key script's dump lines, then the end of the
    run; src/debug.c), several of one cycle among them. Without @, the
    file must hold one record. Otherwise:

      PATH@N     the record of cycle N, which must be the only one
      PATH@N:K   the Kth record of cycle N, from 1
      PATH@N+    the last record (the end of the run), of cycle N
      PATH@+     the last record, whatever its cycle (a run that ends
                 at a cycle the game decides)
    """
    want = None
    if "@" in path:
        path, want = path.rsplit("@", 1)
    records = read_records(path)
    if want is None:
        if len(records) != 1:
            raise MapError("%s: %d records: name one with @CYCLE"
                           % (path, len(records)))
        return records[0]
    if want == "+":
        return records[-1]
    m = re.fullmatch(r"(\d+)(?::([1-9]\d*)|(\+))?", want)
    if m is None:
        raise MapError("%s: bad record selector @%s (@N, @N:K, @N+ or @+)"
                       % (path, want))
    n, k, last = int(m.group(1)), m.group(2), m.group(3)
    match = [r for r in records if r[0] == n]
    if last:
        if records[-1][0] != n:
            raise MapError("%s: the last record is of cycle %d, not %d"
                           % (path, records[-1][0], n))
        return records[-1]
    if k:
        if int(k) > len(match):
            raise MapError("%s: %d records of cycle %d, not %s"
                           % (path, len(match), n, k))
        return match[int(k) - 1]
    if len(match) != 1:
        raise MapError("%s: %d records of cycle %d, expected 1 (@%d:K "
                       "picks one)" % (path, len(match), n, n))
    return match[0]


def dump_planes(path):
    cycle, s = read_dump(path)
    return [[list(s[tag][y * W:(y + 1) * W]) for y in range(H)]
            for tag in ("VIS ", "PRI ")]


# The OBJS section's records (src/obj.h, obj_record): 16 bytes each
OBJ_FIELDS = {"view": 1, "loop": 2, "cel": 3, "pri": 8, "dir": 9,
              "motion": 10, "step": 11, "steptime": 12, "cycletime": 13,
              "flags": 14}


def dump_objects(path):
    """A dump's objects: a list of {field: value}, from OBJS (an empty
    list if there is none). x and y are signed."""
    cycle, s = read_dump(path)
    return parse_objects(path, s)


def parse_objects(path, s):
    """dump_objects for a record's sections, {tag: bytes}."""
    data = s.get("OBJS", b"")
    if len(data) % 16 != 0:
        raise MapError("%s: section 'OBJS' has %d bytes, not a multiple "
                       "of 16" % (path, len(data)))
    objs = []
    for i in range(0, len(data), 16):
        r = data[i:i + 16]
        if r[0] != i // 16:
            raise MapError("%s: object record %d is numbered %d"
                           % (path, i // 16, r[0]))
        if r[15] != 0:
            raise MapError("%s: object record %d: byte 15 is %d, not 0"
                           % (path, i // 16, r[15]))
        o = {k: r[n] for k, n in OBJ_FIELDS.items()}
        o["x"] = int.from_bytes(r[4:6], "little", signed=True)
        o["y"] = int.from_bytes(r[6:8], "little", signed=True)
        objs.append(o)
    return objs


def dump_sound(path):
    """A dump's SND section: {"num", "note", "speaker", "age"} (num and
    note 0xFFFF for none; age, the ticks between the cycle's start and
    the sample), or None if it has none."""
    cycle, s = read_dump(path)
    return parse_sound(path, s)


def parse_sound(path, s):
    """dump_sound for a record's sections, {tag: bytes}."""
    data = s.get("SND ")
    if data is None:
        return None
    if len(data) != 8:
        raise MapError("%s: section 'SND ' has %d bytes, not 8"
                       % (path, len(data)))
    if data[5] != 0:
        raise MapError("%s: section 'SND ': byte 5 is %d, not 0"
                       % (path, data[5]))
    return {"num": int.from_bytes(data[0:2], "little"),
            "note": int.from_bytes(data[2:4], "little"),
            "speaker": data[4],
            "age": int.from_bytes(data[6:8], "little")}


def dump_state(path):
    """A dump's cycle, its 256 variables, and the set of flags set."""
    cycle, s = read_dump(path)
    flags = {n for n in range(256) if s["FLAG"][n // 8] >> (n % 8) & 1}
    return cycle, list(s["VARS"]), flags

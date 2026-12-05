"""Read the expected picture maps (tests/expect/pics/README.md) and
agi16's logical dumps (src/debug.c, docs/ARCHITECTURE.md, "Logical
dumps"), for scripts/check-dump and scripts/check-captures.

This is a host-side test module. It is not part of agi16.exe.
"""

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


def read_dump(path):
    """A dump's cycle and its sections, {tag: bytes}."""
    data = open(path, "rb").read()
    if len(data) < 14 or data[:8] != b"AGI16DMP":
        raise MapError("%s: not a dump" % path)
    version = int.from_bytes(data[8:10], "little")
    if version != 1:
        raise MapError("%s: format %d, expected 1" % (path, version))
    cycle = int.from_bytes(data[10:14], "little")
    sections, pos = {}, 14
    while pos < len(data):
        if pos + 8 > len(data):
            raise MapError("%s: a section header is cut off" % path)
        tag = data[pos:pos + 4].decode("ascii", "replace")
        n = int.from_bytes(data[pos + 4:pos + 8], "little")
        if pos + 8 + n > len(data):
            raise MapError("%s: section %r is cut off" % (path, tag))
        sections[tag] = data[pos + 8:pos + 8 + n]
        pos += 8 + n
    return cycle, sections


def dump_planes(path):
    cycle, s = read_dump(path)
    planes = []
    for tag in ("VIS ", "PRI "):
        if len(s.get(tag, b"")) != W * H:
            raise MapError("%s: no %r section of %d bytes" % (path, tag, W * H))
        planes.append([list(s[tag][y * W:(y + 1) * W]) for y in range(H)])
    return planes

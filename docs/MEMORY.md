# Memory strategy

## Model

Most gr-dos utilities use libc16's small model. agi16 cannot. Its code
will pass 64 KB once the commands, picture drawing, view drawing, motion,
text, menus and save/restore are all in. Its data needs several
segment-sized buffers. libc16 offers the small, compact and large models,
but not medium, so agi16 uses the **large** model:

    wcc -zl -zld -x -ml -0 -s -bt=dos ...
    wlink option nodefaultlibs ... library LIBC16L.LIB

Hot paths (blitters, picture fill, cel drawing, priority checks) start as
C reference code. Where measurement shows they need it, they are replaced
by assembly, which must produce identical dumps (ARCHITECTURE.md).

**Assembler: JWasm** (decided 2026-12-04, matching GR-DOS and libc16).
`scripts/fetch-jwasm` and `patches/jwasm/` are copies of libc16's, so
agi16 builds with the same pinned and patched JWasm.

- Modules are assembled with `-D__LARGE__`, as libc16's members are.
- Every module starts with an explicit `.8086` directive, so that JWasm
  rejects later instructions.
- Each module puts its code in its own `NAME_TEXT` segment of class
  `CODE`, and its routines are far `__cdecl` functions (libc16's
  `docs/ABI.md`).
- `src/video.asm` is the example to follow.

## Largest allocation

`malloc` in the large model comes from libc16's far heap. Each allocation
is one object inside a single segment, and **libc16's limit is 65,530
bytes**: an arena holds at most 65,534 bytes, less a 2-byte block header
and a 2-byte sentinel (libc16 `docs/spec/heap.md`). A larger request
fails.

A `VOL` header's 16-bit length allows up to 65,535 bytes, so agi16:

- checks every resource length against `RES_MAX` (65,530) **before**
  allocating, and rejects a longer resource with a data error naming the
  resource ("picture 12: 65,533 bytes, larger than 65,530"), never a
  crash or a truncated load;
- allocates exactly the resource's length. Decryption works in place,
  and views are never modified (mirrored cels are drawn through a
  160-byte row buffer, ARCHITECTURE.md), so no resource needs extra
  bytes.

No real AGI resource is known to come near this limit. Huge pointers and
resources split across segments are not needed and are not implemented.

## Conventional memory budget

The goal is still to run in a **256 KB** machine (262,144 bytes) with DOS
loaded. All figures are estimates until measured (MILESTONE-1.md, exit
criterion 6). The budget has three parts: fixed allocations, peak
temporary allocations, and the resource heap.

### Outside agi16

| Item | Bytes | Notes |
|---|---:|---|
| DOS + COMMAND.COM (resident) + drivers | ~55,000 | MS-DOS 3.3-class. DOS 2.11 is smaller; to be measured on GR-DOS |
| agi16's PSP and environment | ~800 | 256-byte PSP plus a small environment |

### Fixed (allocated at start-up, for the whole run)

| Item | Bytes | Notes |
|---|---:|---|
| Code | 40,000-65,536 | the CI gate is 65,536 bytes for the whole `.EXE` (below) |
| `DGROUP`: static data and stack | ~8,000 | |
| Picture buffer: visual (low nibble) + priority (high nibble), 160×168 | 26,880 | one allocation from the heap when the display starts (not static: a static far array is stored in the `.EXE`, which it would double); see ARCHITECTURE.md, "Compositing" |
| EGA blit tables: 2 AGI pixels → a plane's nibble, high and low, for each plane | 2,048 | 2 × 4 × 256 bytes; the earlier 512-byte word table needed a shift by up to 12 bits a byte (see "Speed") |
| Packed buffer row offsets | 336 | 168 words: `y × 160` without a multiply |
| Interpreter state: 256 variables, 256 flags, 24 strings × 40, controllers, key map | ~1,500 | |
| The 4 `*DIR` tables, as read | ≤ 3,072 | at most 256 × 3 bytes each |
| Flood-fill span stack | 4,096 | fixed size: 1,024 spans of 4 bytes. It never grows. **Overflow is a data error** ("the fill's span stack (1024 entries) is full"), not a fallback to rescanning as first planned: a correct rescan must know which pixels this fill painted, which takes a 3,360-byte bitmap. The Questive pictures peak at 7 spans (`/stats`), and 2.936's own fill stack is 2,560 bytes of 7-byte entries, about 365, by NAGI's account. `/fault:spans:N` tests the error |
| Animated object table and draw lists | count × ~64 | the count comes from `OBJECT`: 16 in the fixtures (about 1,000); from the heap. Each draw list slot keeps its save area and reuses it within a room, growing it only for a larger cel, so moving objects do not allocate every cycle; after `new.room` they are freed once the old room's saved bytes have been put back |
| Logic call stack and parser scratch | ~512 | the call depth limit is in ARCHITECTURE.md |
| Cel row buffer | 160 | one decoded row of a cel, for drawing mirrored cels |
| Text: message formatting buffers | ~2,200 | the text after `%` substitutions (1,024 characters, more cut off) with a bit each saying which are literal (128), and the wrapped text (1,045) |
| `OBJECT`, decrypted | file size | the item names, for the inventory (8 bytes in the fixtures) |
| `WORDS.TOK`, as read | file size | already indexed by letter, so it is kept as it is for `said` (53 bytes in the fixtures, a few KB in Sierra games) |

Fixed total, with 16 objects and not counting `OBJECT` and `WORDS.TOK`: about **112,100 bytes with 64 KB of code**,
or **86,500 with 40 KB**.

### Peak temporary (allocated and freed within one operation)

| Item | Bytes | Notes |
|---|---:|---|
| Picture resource during `draw.pic` / `overlay.pic` | ≤ its length | freed by the game's `discard.pic` |
| Bitmap for a logic's load-time scan | bytecode length / 8 + 1 | a bit per byte, marking where commands start; freed when the scan ends |

Files and resources are read straight into their own blocks, so there is
no separate read buffer.

Usually no text-window save buffer is needed. Windows are drawn only to
video memory and are erased by blitting the composited buffer back (see
ARCHITECTURE.md). The exception is a window up while the buffer holds a
picture not yet shown (between `draw.pic` and `show.pic`): then the
screen under the window is kept, its own bytes only, on the resource
heap, and freed when the window closes or the picture is shown. A
one-line window takes about 1 KB; the largest, 19 lines of 30 columns,
4 × 161 × 34 = 21,896 bytes. Running out of memory for it is the usual
out-of-memory error (status 3, naming "window").

### What is left for the resource heap

262,144 − 55,800 (outside) − fixed:

| Code size | Heap before overhead | After a 10% fragmentation and metadata reserve, and 4 KB of peak temporaries |
|---|---:|---:|
| 64 KB | ~94,300 | **~80,800** |
| 40 KB | ~119,800 | **~103,700** |

That heap holds every loaded resource (logics, views, sounds, and a
picture while it is drawn), plus the saved backgrounds under animated
objects (the Σ of width × height of drawn cels).

**Heap overhead:** libc16 rounds each block up to a multiple of 4 bytes,
with a 2-byte header and a 12-byte minimum with far data. Each arena ends
with a 2-byte sentinel and up to 14 bytes of paragraph padding. The 10%
reserve covers that and fragmentation until measured. For comparison,
the four milestone 1 fixtures' `VOL.0` files are 76 to 1,573 bytes. Sierra
games' working sets are much larger and must be measured before the 256
KB claim is made for them (local runs only, never committed).

On a 640 KB machine the heap is about 4 times as large.

## Resource heap policy

- One allocator: libc16's far heap, wrapped by `res_alloc` / `res_free`.
  These count current and peak use, and enforce `RES_MAX`.
- **Out of memory** is a data error (exit status 3, ARCHITECTURE.md). It
  names the resource that failed and gives the free total and the
  largest free block. Out-of-memory behaviour is to be compared with
  2.936, which has its own messages and a `show.mem` command.
- `show.mem` reports the free heap and the largest free block.
- `new.room` frees every room-scoped resource, as the original does.
  Logic 0 stays loaded.
- Loading and discarding follow the game's own `load.*` and `discard.*`
  commands. agi16 does not cache anything the game discarded, which
  keeps memory behaviour predictable and comparable with the original.

## Speed

Measured on DOSBox-X's 8086 at `cycles=300`, about the speed of a
4.77 MHz 8088 (`tests/run.sh` prints it as a note, steps 109 and 110),
for Questive's `world` picture: about 205 ticks at 60 Hz (3.4 s) to draw
it with the C picture code, and about 150 more (2.5 s) to show it with
the C blitter, roughly 28 instructions a screen byte. These are the
measurements the design asks for before moving code to assembly
(ARCHITECTURE.md, "Modules"); the blitter is the first candidate, then
the fill. The blitter went from about 240 ticks to 150 by removing a
variable shift and a multiply from its inner loop.

## Executable size

- **Hard gate:** CI fails if `agi16.exe` is larger than 65,536 bytes.
  The limit is reviewed at each milestone, and raising it needs a PR
  that says why.
- **Reported, not gated:** peak heap use for each fixture, and the
  conventional memory agi16 needs (MILESTONE-1.md, exit criterion 6).
- All adapter code is compiled in at first. If the `.EXE` gets too large
  for a 360 KB floppy with a game, adapter code moves into run-time
  overlays. The original used separate `*.OVL` driver files the same
  way.
- libc16 links only the members agi16 calls. There is no `printf`; use
  `libc16_ultoa` and similar.

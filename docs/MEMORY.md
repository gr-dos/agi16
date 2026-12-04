# Memory strategy

## Model

Most gr-dos utilities use libc16's small model. agi16 cannot. Its code
will pass 64 KB once the commands, picture drawing, view drawing, motion,
text, menus and save/restore are all in. Its data needs several
segment-sized buffers. libc16 offers the small, compact and large models,
but not medium, so agi16 uses the **large** model:

    wcc -zl -zld -x -ml -0 -s -bt=dos ...
    wlink option nodefaultlibs ... library LIBC16L.LIB

`malloc` in the large model comes from libc16's far heap, which is a run
of arenas of up to one segment each. Every AGI resource has a 16-bit
length, so each one fits in a single allocation and needs no huge
pointers.

Hot paths (blitters, picture fill, cel drawing, priority checks) are
written in assembly, or in C that uses explicit `__far` pointers to fixed
buffers. That avoids repeated segment reloads.

**Assembler: JWasm** (decided 2026-12-04, matching GR-DOS and libc16).
`scripts/fetch-jwasm` and `patches/jwasm/` are copies of libc16's, so
agi16 builds with the same pinned and patched JWasm. Modules are
assembled with `-D__LARGE__`, as libc16's members are. Each module puts
its code in its own `NAME_TEXT` segment of class `CODE`, and its routines
are far `__cdecl` functions (libc16's `docs/ABI.md`). `src/video.asm` is
the example to follow.

## Conventional memory budget (estimates, to be measured)

| Item | Bytes | Notes |
|---|---:|---|
| DOS 3.3 + COMMAND.COM + drivers | ~55,000 | varies a lot |
| agi16 code | 40,000-64,000 | target ≤ 64 KB, measured every release |
| Static data, stack | ~8,000 | |
| Picture buffer: visual (low nibble) + priority (high nibble), 160×168 | 26,880 | one far segment |
| Interpreter state: 256 variables, 256 flags, 24 strings × 40, controllers, key map | ~1,500 | |
| `WORDS.TOK` (kept in memory, searched in place) | file size | Questive fixtures are tiny; Sierra games are larger, not yet measured |
| `OBJECT` (inventory + animated object count) | file size | |
| Animated object table | count × ~48 | count comes from `OBJECT` |
| Saved backgrounds under objects | Σ cel width × height | the worst case is large, so it is bounded by policy |
| Loaded logics | Σ sizes | logic 0 plus the current room and its calls |
| Loaded views | Σ sizes | kept until discarded |
| Picture resource being drawn | ≤ resource size | freed after `draw.pic` + `discard.pic` |
| Sound being played | ≤ resource size | |

On a 256 KB machine about 200 KB is left after DOS, and about 140 KB
after code and fixed buffers. That is the resource heap. On a 640 KB
machine the heap is about 4 times as large.

## Resource heap policy

- One allocator: libc16's far heap, wrapped by `res_alloc` / `res_free`
  so that use can be counted and reported.
- **Out of memory** reports which resource failed, and how much was free,
  instead of crashing. The behaviour on out-of-memory is to be checked
  against 2.936, which has its own "out of memory" messages and a
  `show.mem` command.
- `show.mem` reports the free heap and the largest free block.
- `new.room` frees every room-scoped resource, as the original does
  (logic 0 stays loaded).
- Load and discard order follows the game's own `load.*` and `discard.*`
  commands; agi16 does not cache anything the game discarded. This keeps
  memory behaviour predictable and comparable with the original.

## Executable size

- Measure `agi16.exe` in CI and fail if it passes a set limit (initially
  64 KB on disk, reviewed at each milestone).
- All adapters are compiled in at first. If the EXE gets too large for a
  360 KB floppy with a game, move adapter code into run-time overlays
  that are loaded and freed. The original used separate `*.OVL` driver
  files the same way.
- libc16 links only the members agi16 calls. There is no `printf`; use
  `libc16_ultoa` and similar.

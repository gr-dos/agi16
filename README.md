# agi16

A native 16-bit real-mode DOS interpreter for Sierra AGI v2 games,
targeting the behaviour of interpreter 2.936, for 8088/8086 and NEC V20
machines with EGA and a PC speaker. It is a separate utility project for eventual
inclusion in GR-DOS
([#2](https://github.com/gr-dos/agi16/issues/2)), not
part of the kernel repository.

**Status:** milestone 1, in progress
([docs/MILESTONE-1.md](docs/MILESTONE-1.md)). The build, the test suite,
adapter detection, loading and checking a game's files
(`agi16 /check DIR`), the logic interpreter (`agi16 /nogfx /trace DIR`
without video), EGA graphics, objects, message windows, keyboard input
and PC speaker sound work, for the milestone 1 command set.

agi16 is an independent implementation. NAGI is consulted as a technical
reference, not ported. Sarien and ScummVM (GPL) are not used as sources.
No Sierra interpreter or game files are bundled. Test games come from
[Questive](https://github.com/questive-tools/questive) (MIT) or other
redistributable material. See
[docs/LICENSE-PROVENANCE.md](docs/LICENSE-PROVENANCE.md) before adding
any code that was not written for this project.

## Usage

    agi16 [DIR]        run the AGI v2 game in DIR (default: current directory)
    agi16 --info       show the memory, DOS version, video mode and whether EGA is present
    agi16 --help       show help (also -h, -?)
    agi16 --version    show version

When saving is implemented (a later milestone), the environment
variable `GRSAVE` will choose where saved games go: `%GRSAVE%\NAME`,
`NAME` being the game directory's name, for example `D:\SAVES\GOLDRUSH`
([docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), "Save directory").

The exit code is 0 on success; 1 for a bad option or operand, or when no
EGA or VGA adapter is present; 2 for bad game data, or a disk error
reading it; 3 when memory runs out; and 4 after Ctrl-Break
([docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)). The test switches
(`/check` and others) are listed by `--help` and in ARCHITECTURE.md.

## Building and testing

    make         # builds agi16.exe
    make check   # checks the fixture baseline (host only, needs python3)
    make test    # size gate, then the DOSBox-X suite (EGA, CGA and minimum machines)
    make clean

`make` needs `curl`, `unzip`, `sha256sum`, `xz`, `git`, a host C
compiler and `make`, which are used to build JWasm. It fetches and checks
three things into `build/`:

- the pinned [libc16](https://github.com/gr-dos/libc16) release
  (`scripts/fetch-libc16`)
- the Open Watcom snapshot that libc16 names
- the pinned JWasm, built with the GR-DOS patches in `patches/jwasm`
  (`scripts/fetch-jwasm`, a copy of libc16's)

To build against a local libc16 checkout instead, use
`make LIBC16_ROOT=../libc16`.

agi16 uses the **large** memory model (`wcc -ml`, libc16's
`LIBC16L.LIB`; [docs/MEMORY.md](docs/MEMORY.md)). C goes through Open
Watcom, and assembly modules (`src/*.asm`) through JWasm with
`-D__LARGE__`. Every module is written in C first. A hot path moves to
assembly only when measurement shows it is needed, using `src/video.asm`
as the pattern, and it must produce the same test output as the C version.

## Conventions

agi16 follows the `gr-dos/*16` conventions of
[hello16](https://github.com/gr-dos/hello16):

- builds on Linux with GNU make
- libc16 only, with no Open Watcom runtime and no `printf`
- tested under DOSBox-X by `make test`
- `main` changes only through a PR, and the `test` check must pass
- DOS-style versions, released when `VERSION` changes

There are two differences:

- **JWasm instead of NASM**, as in GR-DOS and libc16. The assembly is
  linked into the C program rather than built as a separate `.COM`.
- **`VERSION` is `0.00` until milestone 1 is done.** The release workflow
  never releases `0.00`; setting `VERSION` to `0.01` releases the first
  version.

## Documents

| Document | Contents |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | modules, main loop, build layout, test strategy |
| [docs/HARDWARE.md](docs/HARDWARE.md) | target CPUs, adapters (EGA first, CGA a stretch goal), sound, timing, input |
| [docs/MEMORY.md](docs/MEMORY.md) | memory model, conventional memory budget, executable size |
| [docs/COVERAGE.md](docs/COVERAGE.md) | resource formats and command coverage, by milestone |
| [docs/LICENSE-PROVENANCE.md](docs/LICENSE-PROVENANCE.md) | license audit of every reference, and the rules for using them |
| [docs/MILESTONE-1.md](docs/MILESTONE-1.md) | scope, exit criteria and task list for the first milestone |
| [docs/ORACLES.md](docs/ORACLES.md) | comparing agi16's screens with 2.936 and ScummVM run as black boxes: tools, scenarios, limits, results |
| [docs/OBSERVATIONS.md](docs/OBSERVATIONS.md) | what 2.936 was observed to do, and what is still to be observed |

## Files

- `src/agi16.c`: the program (command line, test switches, start-up)
- `src/error.c`, `src/agi16.h`: exit statuses, fatal errors, `machine_restore()`
- `src/dosio.c`: the only file I/O, and the critical-error (INT 24h) handler
- `src/heap.c`: the resource heap, with accounting
- `src/res.c`: the directory, volume, `OBJECT` and `WORDS.TOK` files, and resource loading with its checks
- `src/logic.c`, `src/state.h`: the logic interpreter: the load-time bytecode scan, conditions, commands, the trace
- `src/cmdtab.c`: the command table, generated from `docs/COVERAGE.md` by `scripts/gen-cmdtab` (`make cmdtab`)
- `src/timer.c`, `src/int8.asm`: the 60 Hz timer: the INT 8 handler (JWasm), installing and restoring it
- `src/pic.c`, `src/pic.h`: pictures: the load-time check, lines, pens, the fill
- `src/view.c`, `src/view.h`: views: the load-time check and cel drawing
- `src/obj.c`, `src/obj.h`: animated objects: placement, motion, the draw lists
- `src/debug.c`, `src/debug.h`: the logical dump (`/dump`) and the key script (`/keys`)
- `src/number.c`, `src/number.h`: strict unsigned numbers, for the switches and the key script
- `src/text.c`, `src/text.h`: message windows and the quit prompt
- `src/input.c`, `src/input.h`, `src/kbd.asm`: the keyboard: INT 16h, the arrow keys, `set.key` controllers, Ctrl-Break
- `src/gfx_ega.c`, `src/gfx.h`: the display: the packed buffer, dirty rectangles, the EGA blitter, ROM font text, captures
- `src/video.asm`, `src/video.h`: display adapter detection, the BIOS mode and font, register writes (JWasm)
- `src/int21cnt.asm`: counts DOS calls, for `/int24test` (JWasm)
- `Makefile`: the build (`make`, `make test`, `make clean`)
- `scripts/fetch-libc16`, `scripts/fetch-jwasm`, `patches/jwasm/`: the
  pinned toolchain
- `VERSION`: the version, compiled in and printed by `--version`
- `tests/run.sh`: the test suite, run under DOSBox-X by `make test`;
  `tests/checks.sh`: its check helpers, which `tests/host/harness.sh`
  checks (`make check`)
- `tests/dos/state.c`, `tests/dos/stateio.asm`: the machine-state
  harness, a DOS program the suite runs before and after each step
- `tests/fixtures/`: the pinned Questive games, with their provenance,
  checksums and the command report (`opcodes.tsv`)
- `scripts/agi-opcodes`: lists the logic commands a game uses (for
  `opcodes.tsv`)
- `scripts/make-fixtures`: builds the hand-written fixture games
- `scripts/qpri-manifest`, `scripts/qpri.py`: name the Questive pictures
  of the `qpri` oracle games by their SHA-256 (`tests/expect/qpri/`),
  checked by `tests/host/qpri.sh`
- `scripts/make-malformed`: makes the corrupted fixtures for the
  malformed-input tests
- `scripts/check-captures`: checks the `/gfxtest` framebuffer captures
  against its own expansion of the test screens, and picture captures
  against the expected maps or a dump of the same moment, and message
  windows against a model built from their text
- `scripts/check-dump`, `scripts/picmap.py`: read dumps strictly, and
  compare a dump's planes with a hand-authored map, or its state
- `scripts/dump-diff`: compares two dumps section by section, reporting
  pixels, variables, flags and object fields by name, and draws their
  planes as PNG files; checked by `tests/host/dumpdiff.sh`
- `scripts/check-fill`: predicts the fill test pictures with a
  pixel-by-pixel search of its own
- `tests/host/dumps.sh`: bad dumps the reader must reject, and records picked from files of several
- `LICENSE-NAGI`: NAGI's notice, for the data `src/pic.c` derives from it
- `tests/expect/pics/`: the hand-authored expected picture planes
- `tests/expect/objs/`: the same for the object tests
- `tests/expect/qpri/`: the manifest of the `qpri` oracle games, and
  their approved oracles, named by picture hash
- `.github/workflows/ci.yml`: build and test on PRs and pushes to `main`
- `.github/workflows/release.yml`: tag and release when `VERSION` changes

## License

MIT. See `LICENSE`. The circle pen masks in `src/pic.c` are derived
from NAGI's data and carry its X11-style notice, in `LICENSE-NAGI`. The
JWasm patches in `patches/jwasm/` apply to
JWasm, which is fetched at build time and is not part of agi16.

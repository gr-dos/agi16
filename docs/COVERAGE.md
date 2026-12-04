# Resource and command coverage

Target: AGI v2, interpreter 2.936 (the last AGI2 version: KQ3 2.14,
SQ2 2.0D/F). AGI v3 (combined `DIR` file, compressed resources, more
commands) is out of scope until v2 works.

Plan column: **M1** = needed by milestone 1. That is the commands the
pinned Questive fixtures use (`tests/fixtures/opcodes.tsv`, produced from
the fixtures themselves by `scripts/agi-opcodes`), plus PC speaker sound,
which milestone 1 requires and which has its own hand-written fixture.
Blank = later. The status of each command is tracked in this file as it
is implemented.

There are three separate levels of compatibility:

1. **The M1 baseline**: the commands and behaviour used by the fixtures
   pinned in `tests/fixtures/README.md`.
2. **Newer Questive output**: moving to a newer revision is a deliberate
   fixture update, and any new commands become new milestone scope.
3. **General AGI 2.936 compatibility**: the whole tables below.

`scripts/agi-opcodes` reads the command numbers and argument signatures
from the tables in this file. Changing a table changes how fixtures are
decoded, and `make check` catches any disagreement.

## Resources

| File / resource | Format | Plan |
|---|---|---|
| `LOGDIR`, `PICDIR`, `VIEWDIR`, `SNDDIR` | up to 256 3-byte entries: volume in the high 4 bits, offset in the low 20 bits, big-endian; `FF FF FF` means absent | M1 |
| `VOL.n` | each resource has a 5-byte header: `12 34`, volume, little-endian 16-bit length | M1 (only `VOL.0` in the fixtures; several volumes later). A resource longer than 65,530 bytes is rejected (MEMORY.md). |
| Logic | 16-bit bytecode length, bytecode, then the message section; messages XOR-encrypted with "Avis Durgan" | M1 |
| Picture | vector commands `F0`-`FA`, ending with `FF` (colours, pens, lines, fill, plot) | M1 (everything Questive validates: `F0`-`FA` with every pen) |
| View | loops → cels; each cel is run-length rows, has a transparent colour, and may be mirrored | M1 (including mirrored cels, drawn through a row buffer; the view is never modified) |
| Sound | 4 little-endian voice offsets, then each voice's 5-byte notes (16-bit duration in 1/60 s ticks, 10-bit frequency divider, attenuation), ending with `FF FF`. The PC speaker plays the first voice only. | M1 (hand-written fixture; Questive cannot generate sound yet) |
| `WORDS.TOK` | 26 letter offsets, then prefix-compressed words, each with a 16-bit group number | M1: load it (Questive's is empty); `said` later |
| `OBJECT` | encrypted; animated object count, item names, starting rooms | M1 |
| Save files | interpreter state | later |

## Conditions (test commands)

Bytes `FC` (or), `FD` (not), `FE` (else / goto) and `FF` (if) are control
codes, not commands. The M1 fixtures use `FF` (if) and `FD` (not); `FC`
and `FE` are implemented in M1 anyway, since they are part of decoding
any logic, and are covered by hand-written fixtures.

| # | Command | Args | Plan |
|---:|---|---|---|
| 1 | `equaln` | `vn` | M1 |
| 2 | `equalv` | `vv` | |
| 3 | `lessn` | `vn` | |
| 4 | `lessv` | `vv` | |
| 5 | `greatern` | `vn` | |
| 6 | `greaterv` | `vv` | |
| 7 | `isset` | `n` | M1 |
| 8 | `issetv` | `v` | |
| 9 | `has` | `n` | |
| 10 | `obj.in.room` | `nv` | |
| 11 | `posn` | `nnnnn` | |
| 12 | `controller` | `n` | M1 |
| 13 | `have.key` | — | |
| 14 | `said` | variable | |
| 15 | `compare.strings` | `ss` | |
| 16 | `obj.in.box` | `nnnnn` | |
| 17 | `center.posn` | `nnnnn` | |
| 18 | `right.posn` | `nnnnn` | |

## Actions

2.936 has 175 action commands, numbered 0-174 (`00`-`AE`). Number 175
(`AF`) is Apple IIgs only, and 176 and up are AGI3 only. Sierra's
debugging name table covers only 169 entries, so later names are the
community's. Argument letters: `n` number, `v` variable, `s` string.
Names and argument signatures were taken from ScummVM's `opcodes.cpp`
table (facts about the format only, no code; see LICENSE-PROVENANCE.md).
**They have not yet been checked entry by entry against the AGI Specs
command reference.** That check is a milestone 1 task. The M1 entries
are also confirmed by decoding the fixtures.

Argument differences by version that matter to 2.936: `quit` takes 1
argument (0 only in 2.089), and `print.at` / `print.at.v` take 4
(3 before 2.089).

| # | Hex | Command | Args | Plan |
|---:|---|---|---|---|
| 0 | 00 | `return` | — | M1 |
| 1 | 01 | `increment` | `v` |  |
| 2 | 02 | `decrement` | `v` |  |
| 3 | 03 | `assignn` | `vn` | M1 |
| 4 | 04 | `assignv` | `vv` |  |
| 5 | 05 | `addn` | `vn` |  |
| 6 | 06 | `addv` | `vv` |  |
| 7 | 07 | `subn` | `vn` |  |
| 8 | 08 | `subv` | `vv` |  |
| 9 | 09 | `lindirectv` | `vv` |  |
| 10 | 0A | `lindirect` | `vv` |  |
| 11 | 0B | `lindirectn` | `vn` |  |
| 12 | 0C | `set` | `n` | M1 |
| 13 | 0D | `reset` | `n` | M1 |
| 14 | 0E | `toggle` | `n` |  |
| 15 | 0F | `set.v` | `v` |  |
| 16 | 10 | `reset.v` | `v` |  |
| 17 | 11 | `toggle.v` | `v` |  |
| 18 | 12 | `new.room` | `n` | M1 |
| 19 | 13 | `new.room.v` | `v` |  |
| 20 | 14 | `load.logics` | `n` |  |
| 21 | 15 | `load.logics.v` | `v` |  |
| 22 | 16 | `call` | `n` |  |
| 23 | 17 | `call.v` | `v` | M1 |
| 24 | 18 | `load.pic` | `v` | M1 |
| 25 | 19 | `draw.pic` | `v` | M1 |
| 26 | 1A | `show.pic` | — | M1 |
| 27 | 1B | `discard.pic` | `v` | M1 |
| 28 | 1C | `overlay.pic` | `v` |  |
| 29 | 1D | `show.pri.screen` | — |  |
| 30 | 1E | `load.view` | `n` | M1 |
| 31 | 1F | `load.view.v` | `v` |  |
| 32 | 20 | `discard.view` | `n` |  |
| 33 | 21 | `animate.obj` | `n` | M1 |
| 34 | 22 | `unanimate.all` | — |  |
| 35 | 23 | `draw` | `n` | M1 |
| 36 | 24 | `erase` | `n` |  |
| 37 | 25 | `position` | `nnn` | M1 |
| 38 | 26 | `position.v` | `nvv` |  |
| 39 | 27 | `get.posn` | `nvv` |  |
| 40 | 28 | `reposition` | `nvv` |  |
| 41 | 29 | `set.view` | `nn` | M1 |
| 42 | 2A | `set.view.v` | `nv` |  |
| 43 | 2B | `set.loop` | `nn` |  |
| 44 | 2C | `set.loop.v` | `nv` |  |
| 45 | 2D | `fix.loop` | `n` |  |
| 46 | 2E | `release.loop` | `n` |  |
| 47 | 2F | `set.cel` | `nn` |  |
| 48 | 30 | `set.cel.v` | `nv` |  |
| 49 | 31 | `last.cel` | `nv` |  |
| 50 | 32 | `current.cel` | `nv` |  |
| 51 | 33 | `current.loop` | `nv` |  |
| 52 | 34 | `current.view` | `nv` |  |
| 53 | 35 | `number.of.loops` | `nv` |  |
| 54 | 36 | `set.priority` | `nn` |  |
| 55 | 37 | `set.priority.v` | `nv` |  |
| 56 | 38 | `release.priority` | `n` |  |
| 57 | 39 | `get.priority` | `nn` |  |
| 58 | 3A | `stop.update` | `n` |  |
| 59 | 3B | `start.update` | `n` |  |
| 60 | 3C | `force.update` | `n` |  |
| 61 | 3D | `ignore.horizon` | `n` |  |
| 62 | 3E | `observe.horizon` | `n` |  |
| 63 | 3F | `set.horizon` | `n` |  |
| 64 | 40 | `object.on.water` | `n` |  |
| 65 | 41 | `object.on.land` | `n` |  |
| 66 | 42 | `object.on.anything` | `n` |  |
| 67 | 43 | `ignore.objs` | `n` |  |
| 68 | 44 | `observe.objs` | `n` |  |
| 69 | 45 | `distance` | `nnv` |  |
| 70 | 46 | `stop.cycling` | `n` |  |
| 71 | 47 | `start.cycling` | `n` |  |
| 72 | 48 | `normal.cycle` | `n` |  |
| 73 | 49 | `end.of.loop` | `nn` |  |
| 74 | 4A | `reverse.cycle` | `n` |  |
| 75 | 4B | `reverse.loop` | `nn` |  |
| 76 | 4C | `cycle.time` | `nv` |  |
| 77 | 4D | `stop.motion` | `n` |  |
| 78 | 4E | `start.motion` | `n` |  |
| 79 | 4F | `step.size` | `nv` |  |
| 80 | 50 | `step.time` | `nv` |  |
| 81 | 51 | `move.obj` | `nnnnn` |  |
| 82 | 52 | `move.obj.v` | `nvvvv` |  |
| 83 | 53 | `follow.ego` | `nnn` |  |
| 84 | 54 | `wander` | `n` |  |
| 85 | 55 | `normal.motion` | `n` |  |
| 86 | 56 | `set.dir` | `nv` |  |
| 87 | 57 | `get.dir` | `nv` |  |
| 88 | 58 | `ignore.blocks` | `n` |  |
| 89 | 59 | `observe.blocks` | `n` |  |
| 90 | 5A | `block` | `nnnn` |  |
| 91 | 5B | `unblock` | — |  |
| 92 | 5C | `get` | `n` |  |
| 93 | 5D | `get.v` | `v` |  |
| 94 | 5E | `drop` | `n` |  |
| 95 | 5F | `put` | `nn` |  |
| 96 | 60 | `put.v` | `vv` |  |
| 97 | 61 | `get.room.v` | `vv` |  |
| 98 | 62 | `load.sound` | `n` | M1 (sound) |
| 99 | 63 | `sound` | `nn` | M1 (sound) |
| 100 | 64 | `stop.sound` | — | M1 (sound) |
| 101 | 65 | `print` | `s` | M1 |
| 102 | 66 | `print.v` | `v` |  |
| 103 | 67 | `display` | `nns` |  |
| 104 | 68 | `display.v` | `vvv` |  |
| 105 | 69 | `clear.lines` | `nns` |  |
| 106 | 6A | `text.screen` | — |  |
| 107 | 6B | `graphics` | — |  |
| 108 | 6C | `set.cursor.char` | `s` |  |
| 109 | 6D | `set.text.attribute` | `nn` |  |
| 110 | 6E | `shake.screen` | `n` |  |
| 111 | 6F | `configure.screen` | `nnn` |  |
| 112 | 70 | `status.line.on` | — |  |
| 113 | 71 | `status.line.off` | — |  |
| 114 | 72 | `set.string` | `ns` |  |
| 115 | 73 | `get.string` | `nsnnn` |  |
| 116 | 74 | `word.to.string` | `nn` |  |
| 117 | 75 | `parse` | `n` |  |
| 118 | 76 | `get.num` | `nv` |  |
| 119 | 77 | `prevent.input` | — |  |
| 120 | 78 | `accept.input` | — |  |
| 121 | 79 | `set.key` | `nnn` | M1 |
| 122 | 7A | `add.to.pic` | `nnnnnnn` |  |
| 123 | 7B | `add.to.pic.v` | `vvvvvvv` |  |
| 124 | 7C | `status` | — |  |
| 125 | 7D | `save.game` | — |  |
| 126 | 7E | `restore.game` | — |  |
| 127 | 7F | `init.disk` | — |  |
| 128 | 80 | `restart.game` | — |  |
| 129 | 81 | `show.obj` | `n` |  |
| 130 | 82 | `random` | `nnv` |  |
| 131 | 83 | `program.control` | — |  |
| 132 | 84 | `player.control` | — |  |
| 133 | 85 | `obj.status.v` | `v` |  |
| 134 | 86 | `quit` | `n` | M1 |
| 135 | 87 | `show.mem` | — |  |
| 136 | 88 | `pause` | — |  |
| 137 | 89 | `echo.line` | — |  |
| 138 | 8A | `cancel.line` | — |  |
| 139 | 8B | `init.joy` | — |  |
| 140 | 8C | `toggle.monitor` | — |  |
| 141 | 8D | `version` | — |  |
| 142 | 8E | `script.size` | `n` |  |
| 143 | 8F | `set.game.id` | `s` |  |
| 144 | 90 | `log` | `s` |  |
| 145 | 91 | `set.scan.start` | — |  |
| 146 | 92 | `reset.scan.start` | — |  |
| 147 | 93 | `reposition.to` | `nnn` |  |
| 148 | 94 | `reposition.to.v` | `nvv` |  |
| 149 | 95 | `trace.on` | — |  |
| 150 | 96 | `trace.info` | `nnn` |  |
| 151 | 97 | `print.at` | `snnn` |  |
| 152 | 98 | `print.at.v` | `vnnn` |  |
| 153 | 99 | `discard.view.v` | `v` |  |
| 154 | 9A | `clear.text.rect` | `nnnnn` |  |
| 155 | 9B | `set.upper.left` | `nn` |  |
| 156 | 9C | `set.menu` | `s` |  |
| 157 | 9D | `set.menu.item` | `sn` |  |
| 158 | 9E | `submit.menu` | — |  |
| 159 | 9F | `enable.item` | `n` |  |
| 160 | A0 | `disable.item` | `n` |  |
| 161 | A1 | `menu.input` | — |  |
| 162 | A2 | `show.obj.v` | `v` |  |
| 163 | A3 | `open.dialogue` | — |  |
| 164 | A4 | `close.dialogue` | — |  |
| 165 | A5 | `mul.n` | `vn` |  |
| 166 | A6 | `mul.v` | `vv` |  |
| 167 | A7 | `div.n` | `vn` |  |
| 168 | A8 | `div.v` | `vv` |  |
| 169 | A9 | `close.window` | — |  |
| 170 | AA | `set.simple` | `n` |  |
| 171 | AB | `push.script` | — |  |
| 172 | AC | `pop.script` | — |  |
| 173 | AD | `hold.key` | — |  |
| 174 | AE | `set.pri.base` | `n` | new in 2.936 (also present in 2.425) |

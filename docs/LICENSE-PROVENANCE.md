# License and provenance audit

agi16 is MIT licensed (proposed) and must stay redistributable inside
GR-DOS. This document lists every reference considered, what its license
allows, and how agi16 may use it. Checked 2026-12-04.

Consulting a reference is not a clean-room process, and this project does
not claim to be one. The aim is an independent implementation written for
this project, whose sources are on record here.

## References

| Reference | License | Provenance | Use in agi16 |
|---|---|---|---|
| [NAGI](https://github.com/sonneveld/nagi), Nick Sonneveld, 2001-2002 | X11 (MIT-style). `license.txt` says "Copyright (c) 2001, 2001, 2002 Nick Sonneveld". The notice must be kept in all copies and in supporting documentation, and his name may not be used in advertising. | Its README says: "created by disassembling the original AGI executable and writing equivalent C code". The disassembly was published as a separate package. | **Behavioural reference.** Read it to learn semantics, edge cases and data layouts, then write agi16's own code. Copy no code at milestone 1. If code is ever copied, keep the X11 notice in that file and in this document, and record the file and revision. |
| [AGI Specs](https://agiwiki.sierrahelp.com/index.php/AGI_Specs) (Peter Kelly et al.; v3.0 by Claudio Matsuoka, 1999), AGIWiki | Documentation, with no code license. | Community reverse engineering. | **Primary specification.** Cite chapters in code comments. The command signatures in docs/COVERAGE.md were checked against v3.2 (the ScummVM wiki copy, Tables 6-1 and 6-2 and the Logic chapter). |
| NAGI's picture code, read for `src/pic.c` | as NAGI above | as NAGI above | `src/picture/pic_render.c` and `src/picture/sbuf_util.c` at revision `12665a3e4e6a`, read in December 2026, for: clamping coordinates to 159 × 167 as they are read; the sloped-line stepping; a relative line's 8-bit wrap; the pen's placement, size and edge handling; the splatter pattern's shift register (seed `texture \| 1`, shift right, XOR `B8h`, draw when the low bits are `10`); which screen the fill tests. **Data copied:** the circle pen masks in `src/pic.c` are derived from NAGI's `circle_data` (every other bit of each row, size 5's unused 12th row left out), so they carry NAGI's X11 notice, in `src/pic.c`, in `LICENSE-NAGI` (attached to every release beside `agi16.exe`) and below. No code was copied. The fill algorithm is agi16's own. The AGI Specs' own chapter 7 page refuses automated fetching, so its tables were not compared directly. |
| NAGI's object code, read for `src/obj.c` and `src/view.c` | as NAGI above | as NAGI above | `src/view/*.c`, `src/new_room.c` and the main loop in `src/nagi_main.c` at revision `12665a3e4e6a`, read in December 2026, for: the cycle order around logic 0; loop selection by direction (2-3 and 4 loops, none for more in v2); cel cycling; the step, edge codes (`v2`, `v4`, `v5`) and the put-back on contact or a control line; `set.cel` moving an object back inside the screen and skipping its next step; the contact test; the control line test and `f0`/`f3`; the spiral search for a place; draw order by `y`; the pixel rule, including control values kept and objects writing their priority; `f1`; objects not reaching the screen between `draw.pic` and `show.pic`; what `new.room` does to objects. No code or data was copied. **Disclosed in PR #9:** Questive's `docs/agi-backend.md` was also read while planning this, including its passages describing Sierra routines (the spiral, mirroring, `new.room`, the edges, `set.cel`). They were not used: each of those behaviours above comes from NAGI. The checklist under "Decision" now excludes such passages from planning too. |
| NAGI's input code, read for `src/input.c` | as NAGI above | as NAGI above | `src/ui/events.c`, `src/ui/controller.c`, `src/ui/cmd_input.c`, `src/sys/delay.c` and the main loop in `src/nagi_main.c` at revision `12665a3e4e6a`, read in December 2026, for: which keys are directions (the arrows, the keypad, Home, End, PgUp, PgDn) and their numbers; the toggle against ego's direction; a key's code (ASCII, or the scan code times 256); `set.key`'s map (50 entries, the first match wins, a full map ignored); controllers and `v19` cleared each cycle, controllers also at `new.room`; polling while the cycle waits. No code or data was copied. No Questive passage describing Sierra routines was read. |
| NAGI's text code, read for `src/text.c` | as NAGI above | as NAGI above | `src/ui/msg.c`, `src/ui/printf.c`, `src/ui/string.c`, `src/ui/events.c` (the Enter/Esc wait), `src/sys/gfx.c` and `src/sys/vid_render.c` (the box) and `src/base.c` (`quit`) at revision `12665a3e4e6a`, read in December 2026, for: building the text (`\`, the `%` codes, zero padding); the wrapping rule and its quirks; the 19-line limit and the "Message too verbose" text; the window's place, size, colours and red line; the Enter/Esc wait, `v21` and `f15`; `quit`'s prompt. No code or data was copied. From Questive's `docs/agi-backend.md`, only its black-box observations of 2.936 were used ("Message text": the `%` table; "Leaving a game": the prompt). **Disclosed in PR #11:** while reading those sections, the lines between them were read too, including the "Saving, restoring and restarting" section's list "from Sierra's recovered source" of what saving, restoring and restarting do. Nothing from it was used: agi16 has no saving, restoring or restarting yet, and when it does, that behaviour will be established from NAGI and black-box tests. |
| NAGI's sound code, read for `src/snd.c` and `src/int8.asm` | as NAGI above | as NAGI above | `src/sound/sound_base.c`, `src/sound/sound_gen.c`, `src/sound/tone_pcm.c` (the frequency constant and how a voice's end is handled), `src/initialise.c` (`f9` set at start), `src/base.c` and `src/new_room.c` (where the sound stops) at revision `12665a3e4e6a`, read in December 2026, for: `sound` stopping the sound playing and resetting its flag; the flag set when the voice ends or the sound is stopped; a note of duration 0 skipped, `FFFF` ending the voice; the divider's bits and the attenuation's; `f9` set at start and a cleared `f9` ending the sound; `stop.sound`, `new.room` and `quit` stopping it. No code or data was copied. The interrupt-driven player, the playback record and its locking are agi16's own (HARDWARE.md). No Questive passage describing Sierra routines was read; Questive's `docs/agi-backend.md` was not opened. |
| [`agicommands.pas`](http://www.agidev.com/articles/agispec/examples/logic/agicommands.pas) (Peter Kelly), part of the AGI Specs' distribution | Documentation example, with no code license. | A command and argument-type list from AGI Studio, "based on AGICODES.H". Not interpreter source. | Used, with the spec's prose, where the spec's command table is cut off or disagrees with itself (docs/COVERAGE.md lists each case). Facts about the format only; no code copied. |
| [AGI Studio](https://agistudio.sourceforge.net/help/) help (format descriptions) | GPLv2 project. | Community. | Read for format descriptions only. Copy no code. |
| [Sarien](https://sourceforge.net/projects/sarien/) | GPL (v2 per SourceForge). | Community, based on the specs. | **Not used.** The issue rules out a Sarien port, and its license does not fit. |
| [ScummVM AGI engine](https://github.com/scummvm/scummvm/tree/master/engines/agi) | GPL-3.0-or-later. Derived from Sarien. | Community. | **Not used as a source.** Command names and argument signatures, which are facts about the AGI format, were cross-checked against its `opcodes.cpp` table for docs/COVERAGE.md. ScummVM may be run as a black-box oracle for comparing screen output. |
| [lanceewing/agi](https://github.com/lanceewing/agi) | **None stated. Proprietary Sierra source**, recovered from slack space on original disks. | Sierra On-Line. | **Do not read, do not copy** (decision below). |
| [lucianoaibar/AGI2_16bit_DOS](https://github.com/lucianoaibar/AGI2_16bit_DOS) | None stated. | Decompiled from Sierra's 2.440 executable and drivers. | **Do not use.** |
| Sierra interpreter 2.936 (KQ3 2.14, SQ2 2.0D/F; for example the GOG release) | Proprietary. | Sierra On-Line. | **Black-box oracle only.** Run it under DOSBox-X to compare behaviour. Never commit it, its game data, or anything derived from disassembling it. |
| [Questive](https://github.com/questive-tools/questive) | MIT. | Original. | Generates test fixtures (see below). Its `docs/agi-backend.md` records observed 2.936 behaviour, but also cites Sierra's recovered source: agi16 work no longer opens it, and uses `docs/OBSERVATIONS.md` instead (the decision below). |
| [libc16](https://github.com/gr-dos/libc16) | MIT. | Original, with its own provenance record. | C runtime. |

## Decision: Sierra's recovered source is not read

Decided 2026-12-04: **agi16 contributors do not read Sierra's recovered
AGI source** (lanceewing/agi, or any other copy), and nothing from it
enters agi16. Behaviour is established from the AGI Specs, NAGI (as a
behavioural reference), and observation of the real 2.936 interpreter
and ScummVM as black boxes. This is the most defensible position for
code shipped in an OS distribution.

**Secondhand descriptions.** Questive's documentation cites routines
from that source (`PICTURE.C`, `CMOBJSBR.ASM`, `FINDPOSN.C`) and
describes some of them, for example the cel-mirroring routine. Such
passages are treated like the source itself:

- **May be used:** black-box observations, meaning what 2.936 was seen
  to do with given input, such as Questive's table of how `%` sequences
  display, or the quit prompt's text.
- **Not used as guidance:** descriptions of how a Sierra routine works.
  Where agi16 needs that behaviour, for example mirroring or the nearest
  good position, it is established independently from the specs, NAGI,
  or observation, and the source of the conclusion is recorded in the
  code or the docs.

If a contributor has read the recovered source, they say so in their PR,
and do not implement the parts of agi16 that it covers.

**Checklist for planning and coding** (strengthened 2026-12-05, after
PR #9 disclosed reading such passages while planning):

- Exclude the Questive passages that describe Sierra routines **while
  planning as well as while coding**: do not open them to learn how
  something works. In Questive's `docs/agi-backend.md` these include
  everything citing `FindPosn`/`GoodPos` (`FINDPOSN.C`), `MirrorCell`
  (`CMOBJSBR.ASM`), `NewRoom` (`NEWROOM.C`), `MoveObjs` (`MOVEOBJS.C`)
  and `SetCel` (`VIEW.C`), and `PICTURE.C`; treat any other passage that
  names a Sierra source file or routine the same way. Its black-box
  observations ("Verification", the `%` table, the quit prompt) may be
  read.
- Establish behaviour from the AGI Specs, NAGI (behavioural reference)
  and black-box tests of 2.936 and ScummVM, and record which in the code
  or the docs.
- If such a passage was read anyway, say so in the PR, as for the
  recovered source.

**The isolated reference** (2026-12-05, after PR #11 disclosed a second
exposure): Questive's `docs/agi-backend.md` is no longer opened for agi16
work at all, not even its observation sections, since reading one
section is how both exposures happened. The 2.936 observations agi16
uses are kept in `docs/OBSERVATIONS.md`, which records what was seen and
nothing about how 2.936 does it. New entries come only from black-box
tests. Saving, restoring and restarting, the subject of the passage read
in PR #11, are to be established independently, from NAGI and black-box
tests, and their PR is to say so.

As stated at the top, this is not a clean-room process, and agi16 is not
described as a clean-room implementation.

## Test data

- Use fixtures generated by Questive, and hand-made fixtures written for
  this repository. The Questive fixtures in `tests/fixtures/` come from
  revision `ccbdf8e`. Questive's `docs/provenance.md` records the tutorial
  pictures and views as original works made for Questive, under MIT.
  Questive's license is kept as `tests/fixtures/LICENSE.questive`.
  `scripts/make-fixtures` copies their pictures, unchanged, into the
  `qpri` games it builds at test time, which are never committed; the
  logic beside them is agi16's own. `tests/expect/qpri/MANIFEST`
  records only each picture's SHA-256, size and sources. Oracles approved
  for them are local 2.936 or ScummVM captures of agi16's own games,
  reviewed by a person; no interpreter or Sierra game file is
  committed with them.
- `show.pri.screen` follows the AGI Specs' description alone (no NAGI
  code was read for it); what 2.936 does is to be observed.
- AGI fan games are generally marked "freeware" with no license. Use them
  only for local testing, never in the repository or in CI, unless the
  author gives written permission.
- QT AGI Studio's template game is probably GPL, but that is unconfirmed.
  Do not commit it until its license is confirmed.

## Checklist for each contribution

- [ ] Every new file was written for agi16, or its origin and license are
      recorded in this document.
- [ ] No code from Sierra, Sarien, ScummVM or decompiled sources.
- [ ] No Sierra interpreter or game data in the repository, the CI caches
      or the release archives.

## NAGI's notice

Data derived from NAGI is used in `src/pic.c` (above). NAGI's notice,
from its `license.txt`:

```
COPYRIGHT AND PERMISSION NOTICE

Copyright (c) 2001, 2001, 2002 Nick Sonneveld

All rights reserved.

Permission is hereby granted, free of charge, to any person obtaining a
copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, and/or sell copies of the Software, and to permit persons
to whom the Software is furnished to do so, provided that the above
copyright notice(s) and this permission notice appear in all copies of
the Software and that both the above copyright notice(s) and this
permission notice appear in supporting documentation.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS
OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT
OF THIRD PARTY RIGHTS. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR
HOLDERS INCLUDED IN THIS NOTICE BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL
INDIRECT OR CONSEQUENTIAL DAMAGES, OR ANY DAMAGES WHATSOEVER RESULTING
FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT,
NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION
WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

Except as contained in this notice, the name of a copyright holder
shall not be used in advertising or otherwise to promote the sale, use
or other dealings in this Software without prior written authorization
of the copyright holder.
```

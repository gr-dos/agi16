# Observed 2.936 behaviour

What the real 2.936 interpreter was seen to do with given input, and
nothing about how it does it. This is the only place agi16 work takes
observations of 2.936 from Questive: contributors read this file, not
Questive's `docs/agi-backend.md`, whose sections mix observations with
descriptions of Sierra's routines (LICENSE-PROVENANCE.md, "Decision").

Each entry says what was observed, where the observation was made, and
what agi16 does with it. An entry may be added only from a black-box
test (2.936 under DOSBox-X, given input, its screen or state seen), by
agi16 or by someone else; never from a description of a routine. The
entries below were copied from agi16's own record of what it used (the
comments in `src/text.c`); Questive's document was not opened again to
write them.

## Text

| Observation | Source | agi16 |
|---|---|---|
| In a `print`ed message, `%vN` shows variable N's value, `%mN` message N of the logic, `%gN` message N of logic 0. | Questive, "Message text" (its table of `%` sequences) | the same (`src/text.c`) |
| After those are replaced, the text is formatted a second time, printf style: `%s`, `%d`, `%u`, `%x` and `%c` print values from 2.936's stack. | as above | not reproduced: shown as they are, as ScummVM does (`src/text.c`) |

## Leaving a game

| Observation | Source | agi16 |
|---|---|---|
| `quit(0)` shows a window reading "Press ENTER to quit." and, below it, "Press ESC to keep playing."; Enter quits, Esc plays on. | Questive, "Leaving a game" | the same text and keys (`src/text.c`). Whether `f15` or `v21` change the prompt's wait is not recorded; agi16 ignores them (to be observed). |

## The screen

| Observation | Source | agi16 |
|---|---|---|
| With no `configure.screen` call, the 168-line game area is drawn from screen line 0; lines 168-199 stay black (the status and input lines are off). Text windows are placed with the game area. | 2.936 (Space Quest II 2.0D/F) under DOSBox-X, 2026-12-16: `scripts/oracle-compare`, qpri0 and every other scenario (ORACLES.md, "Results") | draws the game area from line 8, 8 lines lower; everything else on these screens matches once that is allowed for (#26) |

## To be observed

Behaviour agi16 has chosen without an observation, to test against
2.936 when an oracle run is available (MILESTONE-1.md, "Oracles"):

- a cel mirrored in three or more loops that share it (ARCHITECTURE.md,
  "Mirrored cels");
- the quit prompt with `f15` or `v21` set;
- a window opened and closed between `draw.pic` and `show.pic`;
- the length and nesting limits of a message's text;
- where the game area starts after `configure.screen`, which no fixture
  calls yet.

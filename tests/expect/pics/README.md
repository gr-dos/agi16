# Expected picture planes

The visual and priority planes that the hand-written pictures in
`scripts/make-fixtures` (`PIC_LINES`, `PIC_FILL`, `PIC_PENS`,
`PIC_CONTROL`) must draw, worked out by hand from the AGI Specs
(chapter 7) and the behaviour `src/pic.c` lists as NAGI's
(docs/ARCHITECTURE.md, "Oracles": the hand-authored expected maps).
They were not produced by agi16. `scripts/check-dump` compares a
`/dump` with them, `scripts/check-captures --map` a `/capture` of the
picture, and `scripts/check-captures --pri-map` a `/capture` of its
priority screen (`show.pri.screen`, in the `pr` games).

Each `.map` file is a list of operations applied in order to a
160×168 grid; `V` and `P` are the visual colour and the priority, or `-`
to leave that plane as it is:

    fill V P                    every pixel
    px X Y V P                  one pixel
    h Y X0 X1 V P               row Y, X0 to X1 inclusive
    v X Y0 Y1 V P               column X, Y0 to Y1 inclusive
    rect X0 Y0 X1 Y1 V P        inclusive

`#` starts a comment.

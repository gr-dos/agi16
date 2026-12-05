# Expected object pictures

The visual and priority planes the object tests in `scripts/make-fixtures`
(`OBJ_GAMES`) must leave, worked out by hand from the rules in
`src/obj.c` and `src/view.c` (the AGI Specs, and NAGI's behaviour where
marked). They were not produced by agi16. The format is that of
`tests/expect/pics/README.md`.

All the tests use `TEST_VIEW`, whose cels are 4 × 3 with transparent
colour 0 ("." below):

    loop 0 cel 0:  1 2 . .      loop 0 cel 1:  9 10 .  .
                   3 3 3 3                     11 11 11 11
                   . 5 5 .                     .  12 12 .

Loop 1 shows loop 0's cels flipped; loop 2 is all colour 6, loop 3 all
13. An object at (x, y) covers x to x + 3 and y − 2 to y.

`olayers` uses `TEST_VIEW2` (view 1): loop 0 as above but cel 1's last
row is `. . 12 12`; loop 2 one 6 × 5 cel of colour 6; loop 3 one 2 × 2
cel of colour 13.

Rules the arithmetic uses:

- The priority band of row y is 4 above row 48, then 5 + (y − 48) / 12:
  9 for rows 96-107, 10 for 108-119, 12 for 132-143, 14 for 156-167.
- A cel pixel over priority 3 or more is drawn if the object's priority
  is at least the picture's there, and writes the object's priority. Over
  a control value (0-2), the first value below it in the column that is
  not one decides, and the control value stays (NAGI).
- `set.view` comes before `position` in every test, while the object is
  at y 0, so its cel crosses the top edge: NAGI's `set.cel` moves it and
  it skips its next step. So the first cycle draws but does not move, and
  after cycle n ≥ 1 a moving object has made n − 1 steps.
- Each cycle advances the cel (cycle time 1): after cycle n, a 2-cel loop
  shows cel n mod 2.

# Inspection and cleanup, napkin-a001

One AI (Claude Opus 5.6) wrote and reviewed this; no human or second reviewer.

## Inspected

- Hephaestus runtime source (init, buffers, dispatch, copy); used unchanged. Morphogeometria-a003 source, from which the idea came.
- The reference (`src/reference.odin`) and the shaders were written separately where it pays: other scoring formula for pairs,
  other enumeration of groups, other way to build signs and copies. They share the random numbers, `cell_at`, and the
  wiring table made by `wire`; a fault there is caught only by the judge's exact figures.
- The judge works out all coverages, and 200 of the 224 healing cells, from the description alone, and repeats 8 noisy
  wiring cells with its own random numbers.

## Found and repaired

1. The judge had the six C1 figures for the copies one place off (they are for one to six lost cells; the file says "0 to 6"
   and lists six). First verdict "C1 wrong, 34 points"; corrected in the judge, the predictions file is untouched.
2. The judge took two minutes on one core; its independent parts now run side by side.
3. One planted fault asked for more cells than exist, looped for ever and lost the device in that process. It was replaced by one
   that ends. The hang came from the test, not from the sweep.

## Tried against the result

- One of the 8 own runs was 2.4 standard errors off (73.27 against 75.95). Six fresh runs of 1,000: 75.28, 1.2 standard errors.
- 15 faults planted in the shaders, one at a time: all 15 noticed by the comparison with the processor.
- Four altered result rows, one per game: the judge rejected the prediction concerned each time.
- The whole sweep played a second time: the result file is byte-identical.
- Card against processor: 839,680 games, all sums of all 820 cells equal.

## Not settled

- A4 failed; the explanation by the number of candidates is after the fact.
- 24 healing cells with 8 bits and two or three wrong cells have no complete enumeration, only processor against card. For no loss
  and two wrong the formula of C3 confirms them.
- The echo and random-liar games have no independent noisy run; there only processor and card agree.
- Hephaestus clears nothing and ends a copy without a barrier for the host; harmless here (parity), but formally open.
- The models are not the tiles.

# Inspection and cleanup: theseus-a001

## Inspected before building

- The lab's healing tiles (holotsugi, holotsugi-dyadic, kintsugi and their children, read earlier in this session): all heal between hits,
  with a healer that never fails. That assumption is what this package drops. No code was taken from them.
- The Orraea-Odin sources and the Discovery Atlas were searched for the idea (Toom, Gacs, eroders, computing under failure): none
  found. "Theseus" is only the name of an episode in hepar.
- Does the study measure the question? The question is whether a computer whose repair can fail still computes. So failures hit
  the output of every cell, after voting and computing, and the result is compared with exact arithmetic.

## Defects found and repaired

| Defect | Repair |
|---|---|
| **The hunt measured the wrong thing.** Votes were first ranked by how long sheets last under random failures. A 7-cell vote was called the strongest on that ground, but a fair 3 x 3 block lasts as long, and struck holes killed both far below the "limit" | a second measure, the healing limit (a struck hole must close under fire); the hunt was run again on it and the named votes were replaced; both numbers are reported |
| The hunt had raced only votes that can heal, so the fair block was not seen as a rival | all 40 votes of the window are measured both ways |
| The struck-hole test used the doubling machine at 1 %, where every vote but one came through every hole | moved to rule 110 at 0.8 % for 3,000 ticks, where it separates them |
| Planted fault "most crossings are not tried" was missed: the healing criterion tried points that can never matter | proved that only the cells asked need trying; the dead code is gone and the rule is simpler |
| Planted fault "too small a digit passes" was missed: no test had a reading below the truth | a test where every cell goes dark or lies must be judged wrong at once |
| The 31-cell pattern was first typed with one cell too many | the bounds check stopped it; a test pins the number of cells of each vote |
| The build script took the test runner's log on stderr for an error and stopped before any run | repaired |
| The first sealed build (a001) failed: the Python check expected sheets above the lasting limit to die within 400 ticks on 48 x 48, but the limit is defined over 1,500 ticks on 64 x 64 | the check probes the limit as defined; sealed again as a002, a001 is registered as failed |

## Tried to disprove

- **Is something protected after all?** Failures replace a cell's written answer after its vote and its computation, so a wrong
  vote, a wrong sum and a wrong store are all covered. Not covered: the common clock, the wiring, the program, the perfect
  start and the outside reader. The README says so.
- **Does the truth leak into the machine?** `run_machine` keeps the true values beside it to judge readings and to tell the
  liar what to lie about. `tick` never receives them. The demo page is written separately and behaves the same way.
- **Is the hardest case the hardest?** For independent failures, yes: every small run checks that its wrong cells lie inside the
  worst case on which the limits are measured. For chosen cells, no: a thin line round a sheet never closes (README, Limits).
- **Is the big T luck?** Its limits were chosen by a hunt and may flatter it. The Python check probes them again with failures from another
  generator, at 80 and 150 % of the healing limit and 85 and 125 % of the lasting one (below the lasting limit the big T is followed for
  300 ticks only, as this check is slow).
- **Would the run at 25 % survive a hole?** Not to be expected: it is above the healing limit of its vote and the README marks it so.

## Unresolved

- No proof of survival for ever at the measured rates; the known proofs need far smaller ones.
- The healing limit is measured for one hole size on one sheet size. It should fall for larger holes.
- A cell that asks 31 others is charged one failure like a cell that asks 3.
- The hunt was short, its tries depend on timing, and wider windows were still improving.
- Failures of the clock, and cells that do not tick together, were not tried.

## Cleanup

- Removed: the first hunt's programs, the trial that compared fair and lopsided votes (its measure is now in the library as
  `hole_heals`), vote-only rest ticks (they helped only small votes), development outputs.
- Kept: the hunt program and its results (`trials/wide`, `receipts/hunt_dev.txt`), the log of the failed build, all receipts.

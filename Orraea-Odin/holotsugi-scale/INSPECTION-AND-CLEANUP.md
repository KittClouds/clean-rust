# Inspection and cleanup, holotsugi-scale-a001

Self-audit by the AI that wrote the study. Nobody else has reviewed it.

## Inspected

- **Donors, read-only:** `holotsugi` (sheet, regrowth, doubt, the stuck search of its gates) and `holotsugi-qst` (its laws
  and rule). Nothing of them is imported; the law is written again for any width and height. Neither was changed.
- **The question:** does the T law keep its two faculties, regrowth by neighbours and reading by resemblance, when the sheet
  grows? Measured: free bits, distance, smallest stuck loss, random losses and wrong cells for one big sheet against colonies.
- **Execution path:** `cli/main.odin` calls `make_grid`, `weigh_part`, `short_laws`, `smallest_stuck`, `smallest_by_rows` and
  `shrink`; `cli/curves.odin` calls `peel`, `recoverable`, `doubt` and `recognise` on the same random losses for every arm.
  The true sheet is used only to judge the result.

## Defects found and repaired

| defect | repair |
|---|---|
| The first full run hung. The row search counted a look per row, but tried every subset of the free cells inside one look; a row with 30 free cells meant a billion subsets | subsets are tried by number of cells, each one counted as a look, so the budget bounds the time |
| The Python check took 8 minutes on the small run; its cell search recounted every T at every step | counts kept per T; 28 seconds on the full run |
| The first count of four-cell laws used a tangled rule to count each law once | each law is counted at the one split that pairs its two smallest cells; a unit test and the Python check (all sets of four) agree |
| The first Griesmer bound added one too many | fixed; unit test with the Hamming code and 32 x 8 |
| The small run used 14 threads; three planted faults at a time would have overloaded the computer | 4 threads in the small run |
| Where the row search ran out of budget, a smaller stuck loss found by the cell search or by shrinking was not reported as the smallest (15 x 6, for example; attempt a002) | the smallest found by any of the three searches is reported, with the search that found it |
| The first sealed build (attempt a003) missed 3 of 18 planted faults. A tie in reading by resemblance called clear was noticed by nothing. Two others had no effect at all: no sheet of the 198 counted has a law of three cells, so not counting them changes nothing; and letting the least suspect cells doubt first gave the same result as the most suspect first in every recorded case (1,272 cases, all counts) | a unit test puts a sheet halfway between two legal ones and demands no clear answer; a unit test demands that every two wrong cells of 8 x 8 mend; the Python check now redoes 8 wrong cases per step instead of 2; the two faults without effect were replaced by faults that act (laws of two not counted; only the most suspect cells may doubt) |
| A results array was returned by reference from the Python workers, so confirmations were counted four times | a copy is returned |

## Tried to disprove

- **Is "smallest stuck loss" real?** Every stuck loss written is checked against every T, in Odin and again in Python. The
  search row by row, the search cell by cell (on sheets up to 256 cells) and the shrinking of random losses never
  contradict each other: where one proves there is nothing below a size, the others find nothing below it either.
- **Is 8 x 8 = 24 an artefact of one search?** The cell search alone confirms it (17.7 million looks, `receipts/confirm.txt`),
  as did the Python check of holotsugi.
- **Is 16 x 8 = 36?** The stuck loss of 36 is checked against every T. That nothing smaller exists is shown by the Odin row
  search and again by a row search written separately in Python, which keeps every turn of the first row instead of one
  per mirror class (`receipts/rows_check_16x8.txt`: none up to 35, 50.3 million looks). The cell search did not finish.
- **Is the 4, 12, 40, 128 pattern only the single lit cell?** No: the distance is measured by weighing all 2^k sheets
  (16 threads for 32 x 16 and 32 x 32), not from that pattern.
- **Do colonies get the same losses?** Yes: the lost cells are drawn over all cells of the creature, so a colony can lose
  most of one member.

## Unresolved

- For 87 sizes the smallest stuck loss is open: no stuck loss below the distance was found, but the searches ran out of
  budget. For 101 more, a stuck loss below the distance was found, but not proved the smallest.
- The cell-by-cell search did not finish on 16 x 8; that result rests on two row searches, written separately.
- The distance pattern 4, 12, 40, 128 is not proved to continue beyond 32 x 16.
- Following through noise (the QST part) was not scaled.
- Aimed losses (cutting out the triangle shapes on purpose) were not tried; random losses flatter every arm.
- Reading by resemblance was not run at 32 free bits (2^32 sheets per reading).

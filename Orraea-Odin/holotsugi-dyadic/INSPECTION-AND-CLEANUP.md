# Inspection and cleanup: holotsugi-dyadic-a001

## Inspected before building

- The donors, read, not changed: `holotsugi` (the 8-byte creature: `src/mend.odin`, its doubt), `holotsugi-qst` (the
  4-byte body) and `holotsugi-scale` (grid, regrowth, row search, cell search, doubt, curves, its Python check and
  receipts). The law is the same in all three; holotsugi-scale's receipts are used as a reference by the Python check.
- The outside analysis, claim by claim (README section 6). Before building, its cheapest claims were tried in a scratch
  script (not part of this package): the strided laws hold, two-span 16 x 8 has d = 48, and the vote mends 96 of 512.
- Whether the study measures the question: the question is whether the doubled T makes neighbour-only mending keep up
  with the code. So the exact smallest stuck loss is compared with the distance, and the vote with the best reader where
  that can be run, and with placed damage as well as random damage.

## Defects found and repaired during the build

| Defect | Repair |
|---|---|
| The row search counted only the rows it went down into, not the choices refused by the bottom-edge check, so its budget did not bound its time (the quick run took 9.5 minutes instead of seconds) | every choice tried counts as a look |
| The proved floor (where the row search did not decide) was off by one: after a probe found a stuck loss of s cells, s - 1 was treated as unproved | the search keeps "a stuck loss of hi cells exists" as its upper end |
| Planted fault "an undecided probe counts as none" was missed: the floor then claims more than it proved, and nothing checked it | the floor search moved into the library (`proved_floor`); a unit test starves its probes (budgets 1 to 1,000,000) on 16 x 8, where the true smallest (36) is known, and demands a floor below it. The fault is now caught |
| The Python check compared weights without the empty sheet, which the Odin output lists | compares the full list |
| The Python check failed on a numpy integer type | cast to 64-bit integers |
| The Python cell search for the T law alone took most of a minute | limited to 48 cells for the T law (holotsugi-scale's check covers it), 64 for the doubling laws |
| A first test of the floor used budgets at which the probes happen to find the true stuck loss, so a wrong floor was pulled back to the truth by luck | budgets of 1 and 10 added, at which every probe is undecided |

## What was built, and how it is shared

- `src/sheet.odin`: the grid copied from holotsugi-scale (not imported, so the sealed donor cannot change under this
  package), plus the strides (`doubling_shapes`) and the laws of any set of strides (`shape_laws`), with cells that meet
  twice cancelled. One law generator serves the T law, the doubling laws and any sheet size.
- `src/laws.odin`: regrowth, rank, short laws, the old doubt, the nearest sheet, weights (now also returning a lightest
  sheet), the cell search and shrinking, copied and generalised to any law list.
- `src/rows.odin`: the row search generalised from one stride to any set of strides, including laws that reach round the
  bottom edge (checked when their upper row is chosen) and laws within one row; a parallel version without a budget for
  the long search; the proved floor.
- `src/flip.odin`: the vote, on sheets of any size.
- `src/spans.odin`: two-span sheets.
- Duplication left in place on purpose: the grid, regrowth, cell search and shrinking exist in holotsugi-scale and here.
  Merging them would mean editing a sealed donor. A later shared library could take both.

## Tried to disprove

- **Are the doubled Ts really laws?** Every law of every size is checked against every basis sheet in Odin, and derived a
  second way in Python (squaring the polynomial as a polynomial) and checked against a basis built there.
- **Is "16 x 8 = 40" an artefact of the row search?** The row search with only the T law gives holotsugi-scale's 36 again.
  The Python cell search, a different method, agrees on every size it decides (up to 64 cells), for both law lists.
- **Is the 32 x 16 result real?** It rests on one search method (rows, run in parallel). The rows code is the one checked
  against the cell search on small sizes, and every stuck loss it reports anywhere is checked against every law. The main
  run's own budgeted search proves only "none up to 93". The long search was rerun from the sealed source and gave the
  same answer with the same number of looks (266,900,897,429) and tasks (1,235,433).
- **Does the vote really improve with size, or do the trials flatter it?** Every recorded case of the vote is redone in
  Python from the wrong cells alone, with the rounds counted. The big sheets have fewer tries (300 and 100), stated.
- **Does mending far past d/2 mean a stronger code?** No. The placed attack shows the vote fails below d/2 against an
  adversary (3, 11 and 50 placed cells). The distance does not change at all; only random damage improves.
- **Is the T-law baseline honest?** The doubt of holotsugi is copied as it was. The vote with T laws only is shown too,
  and is worse than the doubt; it is not used to make the doubling laws look better.
- **Random draws differ from holotsugi-scale.** The T-law curve for 32 x 16 reaches 384 here and 368 there; at 384 lost
  cells it heals 1,984 of 2,000 here and 1,979 there, either side of 99 %.

## Unresolved

- 111 of 224 sizes are open for the doubling laws; 32 x 32 is open (nothing stuck up to 143 proved).
- The 32 x 16 doubling result rests on the row search alone (no second exact method at that size).
- Placed attacks used one placement; the fewest cells that beat the vote may be fewer still.
- The best reader was run only up to 16 free bits, so on 32 x 16 and larger it is not known how far the vote is from it.
- The QST part (following a changing byte) was not combined with the doubling laws.
- Wiring across half the sheet: whether this still counts as a living sheet of neighbours is a question of design, not
  answered by measurement.

## Cleanup

- Removed: the smoke test used while building (`trials/smoke`), scratch outputs in the output folder, the development
  binaries. The scratch script that tried the outside claims first lives outside the package and was deleted.
- Kept: all receipts, the attempt list, both logs of the long search.
- The manifest was rewritten once after the seal (`-Reseal`), to take in `receipts/deep_32x16.txt`,
  `receipts/deep_32x16_dev.txt`, `receipts/ATTEMPTS.json` and this note; the reseal refuses if any code, result or receipt
  changed since the seal.

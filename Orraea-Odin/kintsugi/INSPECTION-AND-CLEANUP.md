# Inspection and cleanup, kintsugi-a001

Done by the same AI that built the package. No human or second reviewer has looked at it.

## Inspected

- Whether the cells know too much. `next` gets the own state, eight neighbours and the rule, no place. `heal` compares with
  the picture only after everything has come to rest. The rule is made from the picture; the README says so.
- `heal_known`, the quick look inside the hunt, does know the picture. A unit test compares it with the cells, and every
  promise is played by the cells themselves before it is reported or sealed.
- The two lower bounds: as arguments, and for 3 x 3 by trying everything.
- The rule in three separate versions: Odin, Python, and JavaScript in the demo. The demo was compared by hand: same steps
  from the seed for all four designs, same number of wrong cells that stay (28 of 115, 0 of 138, 0 of 184, 0 of 840).
- The demo in a browser: breaking by dragging, one cell left, whole again.
- The repository was searched for an earlier cell rule of this kind; none was found, nothing is imported from other tiles.

## Found and repaired

| Defect | Repair |
|---|---|
| The count of all holes took the cup for 25 cells; it has 23. Two cells that do not exist were counted in, and every gate passed | Uses the number of cells; each cell must have a state; the checker counts again on its own |
| Sealing could have skipped the growth from the seed and no check would have noticed (found by a deliberate fault) | Test over all possible seeds |
| That new test first ran on a half-loaded design and said every cell can be the seed, which the lower bound rules out | Loads the design again, and now expects the number the bound demands |
| `DOUBT` healed only about 60 % of single wrong cells, counting those outside | Replaced by `FIT` |
| `FIT` with a vote for itself kept wrong growth alive | The own state only decides between equals |
| Without a frame wrong cells at the edge stay | Frame, as a third colour |
| The first engine looked at the whole plane in every step, too slow for all wrong patches | Looks only at cells near a change; a unit test compares it with the plain way |
| Holes together with wrong cells had not been measured | Added, with the checker |

## Removed

The first search programs in `trials`. The rule `DOUBT` stays because the README reports it as a failed idea and tests use it.

## Run again

Everything, by `build-kintsugi.ps1`, after the last change to code or text.

## Open

- Whether five states are enough for the bowl. Searches with 3 + 1 + 1 and 2 + 2 + 1 states found nothing.
- Whether a rule that uses passing states could need fewer than the numbers for "any 2 x 2 survives". The bound proven for
  all rules is weaker: all 2 x 2 pieces must differ.
- Wrong cells in the frame, and more than one wrong patch at a time, have no promise.
- The checker does not repeat the search, the wrong 2 x 2 patches of the bowl, the trials with cells one at a time, or the
  counts of four-neighbour lines.
- Cells with failing or changing rules were not tried.

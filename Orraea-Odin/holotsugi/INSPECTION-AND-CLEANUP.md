# Inspection and cleanup, holotsugi-a001

Done by the same AI that built it. No human or second reviewer has looked at it.

## Inspected

- HOLO (`holo/src`), Kintsugi (its README, receipts and rules) and the notebook entries on both. Nothing is imported: HOLO
  works on 1,024 cells with keys, Kintsugi keeps a fixed picture in its rule. What passes on is the idea of each.
- `kintsugi-fano`, which another session was building at the same time, also mends by XOR, with families of seven far-apart
  cells and 3 values each. Here the law is about touching cells and one sheet is 8 bytes. It was not changed.
- Whether anything knows the answer: `regrow`, `doubt` and `recognise` get the cells and the list of lost ones, nothing else.
  Lost cells are filled with rubbish before every test.
- The rule in three versions: Odin, Python, and JavaScript in the demo. The demo gives the same 256 sheets, the same beats for
  all 64 hole sizes and mends the same number of two and three wrong cells (63 of 63, 1,929 of 1,953).

## Found and repaired

| Defect | Repair |
|---|---|
| Two gates could loop without end when the law was broken (found by planted faults) | A limit that counts as a failure |
| Two planted faults were missed: `read` that never notices damage, and one unclear sheet among eight | A check for each |
| A simple rule, turn over the cell with three or four broken Ts, mended all pairs but two | The cells forget and regrow instead; all pairs mend |
| The Python check took 42 seconds because each table was one long row of random numbers | Every line of a table has its own; 12 seconds |
| In the demo the answer lay below the edge of the window | Smaller sheet |

## Removed

The first way of mending wrong cells; it stays only in `trials/healing`, as the comparison.

## Open

- Whether neighbours could find more wrong cells with a better rule or with a little memory of their own.
- Whether a law wider than 3 x 3 does better in 8 bytes.
- The Python check does not repeat the search over laws or the figures for the code with 12 bits.
- No search of the literature for this square.

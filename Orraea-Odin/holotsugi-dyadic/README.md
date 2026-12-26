# holotsugi-dyadic-a001: the T law at every doubled stride

The holotsugi creatures keep one law: in every T of four cells (three in a bar, one under its middle) an even number is lit.
Every row is then the row above it run through rule 150. The study `holotsugi-scale` found that on large sheets this law
is too weak for cells that see only their neighbours: on 16 x 8 a loss of 36 cells gets stuck although the content
survives up to 39, and wrong cells are mended no better on big sheets than on small ones.

An outside analysis (pasted into the session, not by its author here) pointed out that the same sheets keep the T law at
every doubled stride, and claimed this repairs both problems. This package builds that and measures it, claim by claim.

Classical computation only, integers only. Review: AI only, by the agent that built it. Decision: HOLD.

## 1. Why the doubled T is a law, and what it costs

Over the numbers 0 and 1, squaring a sum squares every term (the cross terms come in pairs and cancel). So
(x^-1 + 1 + x)^2 = x^-2 + 1 + x^2, and after j squarings x^-s + 1 + x^s with s = 2^j. On a legal sheet the row s rows down is
the row above run s times through rule 150, so it is the sum of the cells s to the left, at, and s to the right. That is
the T again, s times as wide and s rows tall.

- **Nothing is stored.** The sheets are exactly the old ones; only the cells' checks change.
- **Every cell gets 4 checks per stride.** On w x w/2 sheets the strides are 1, 2, 4 ... h/2: 8 checks per cell on
  8 x 4, 12 on 16 x 8, 16 on 32 x 16, 20 on 64 x 32, 24 on 128 x 64.
- **The price is reach.** The widest T on a 32 x 16 sheet joins cells 16 apart, half way round. Cells no longer see only
  their neighbours; they are wired to cells across the sheet. Reach doubles with the sheet.

On other sizes, strides beyond the sheet come round again with other reaches, and are laws as well. Every law used was
checked against every basis sheet of every size, in Odin and in Python (where the laws are derived again by squaring the
polynomial).

## 2. Lost cells: the smallest loss that gets stuck

A loss is stuck when no law misses exactly one of its cells; then nothing more regrows. The lit cells of a legal sheet are
always such a loss, so the smallest stuck loss is at most the distance d (the fewest cells in which two legal sheets
differ). Equal means local regrowth keeps every promise the information makes.

Exact, by a row-by-row search extended to all strides (each law is checked as soon as both of its rows are chosen):

| Sheet | k | d | T law alone | Doubling laws |
|---|---:|---:|---|---|
| 8 x 4 | 8 | 12 | 12 | 12 |
| 8 x 8 | 8 | 24 | 24 | 24 |
| 16 x 8 | 16 | 40 | 36 (proved) | **40 (proved)** |
| 16 x 16 | 16 | 80 | 72 or fewer | **80 (proved)** |
| 32 x 16 | 32 | 128 | 108 or fewer | **128 (proved, separate long search)** |
| 32 x 32 | 32 | 256 | 216 or fewer | none up to 143 proved; open |

- Over all 224 sizes from 3 x 2 to 32 x 32 with three or more free bits, the doubling laws reach the distance, proved, in
  **100 sizes** (the T law alone in 22), the largest 20 x 32 (640 cells).
- Every one of the 93 stuck losses the T law has below its distance regrows completely under the doubling laws.
- It is not universal: 5 sizes are proved to stay below the distance (12 x 12 gets stuck at 60 of 72), 8 more have a
  stuck loss below it found, and 111 are open (the search ran out of budget).
- The 32 x 16 result comes from `trials/deep` (the same row search on 12 threads, without a budget). The main run, with a
  budget, proves only that nothing is stuck up to 93; see `receipts/deep_32x16.txt`.

Random losses, 2,000 tries per point; the largest loss healed in at least 99 % of tries:

| Sheet | T law | Doubling laws | Every short law | Possible at all |
|---|---:|---:|---:|---:|
| 8 x 4 (32 cells) | 18 | 19 | 19 | 19 |
| 16 x 8 (128) | 84 | 100 | 104 | 104 |
| 16 x 16 (256) | 184 | 224 | 224 | 224 |
| 32 x 16 (512) | 384 | 432 | 464 | 464 |
| 32 x 32 (1,024) | 768 | 928 | 960 | 960 |

The doubling laws are 4 per cell per stride: 2,048 on 32 x 16 against 9,600 short laws in all. They close most of the gap,
but not all: at 464 lost cells of 32 x 16 they heal 353 of 2,000 tries, where all short laws heal 2,000.

## 3. Wrong cells: the vote

Each cell counts its broken laws. Cells where more than half are broken turn over, all at once; if none qualifies, the
cells with the most broken laws turn. Repeat until nothing is broken, or give up after 100 rounds. A sheet that ends sound
can still be the wrong one; those silent failures are counted apart.

Largest number of random wrong cells mended in at least 99 % of tries:

| Sheet | Tries | Doubt of holotsugi (T law) | Vote, T law | Vote, doubling laws | Nearest sheet (best possible) |
|---|---:|---:|---:|---:|---:|
| 8 x 4 (32 cells, d 12) | 1,000 | 2 | 1 | 3 | 5 |
| 16 x 8 (128, d 40) | 1,000 | 4 | 0 | 18 (14 %) | 32 (25 %) |
| 32 x 16 (512, d 128) | 1,000 | 8 | 0 | 104 (20 %) | not run (2^32) |
| 64 x 32 (2,048) | 300 | not run | 0 | 512 (25 %) | not run |
| 128 x 64 (8,192) | 100 | not run | 0 | 2,176 (26.6 %) | not run |

- **The vote improves with size.** The share of wrong cells it mends grows from 14 % to 26.6 %, where the old doubt stays
  at a few cells. On 128 x 64 (16 bytes of content) it mends 2,176 wrong cells in all 100 tries, 2,304 in 98, 2,432 in 2.
- **It stays well below the best reader on 16 x 8:** 18 against 32.
- **Silent failures happen.** On 16 x 8 the first ones appear at 22 wrong cells (7 of 1,000); on 8 x 4 already at 4 wrong
  cells, below half the distance. On the large sheets failures are mostly "gave up", which at least is noticed.

## 4. Wrong cells placed on purpose

The sheet grown from one lit cell is the lightest sheet of this family (weight 12, 40, 128; on 64 x 32 and 128 x 64,
416 and 1,344 are the lightest known). Turning cells inside it is the natural attack: at half its weight the true sheet and
the true sheet plus it are equally near, and past that no reader can be right.

| Sheet | Half of d | Fewest placed cells that beat the vote (200 tries per count) | Random wrong cells it mends (99 %) |
|---|---:|---:|---:|
| 8 x 4 | 6 | 3 | 3 |
| 16 x 8 | 20 | 11 | 18 |
| 32 x 16 | 64 | 50 | 104 |

At 63 placed cells on 32 x 16 the vote mends 91 of 200 tries and is silently wrong in 41; 63 random cells it mends in all
200. **The vote's promise against an adversary is below half the distance, even where it mends far more random damage.**
The best reader would mend every placed attack below half the distance.

## 5. Two-span sheets (a different law)

Rows alternate a bar of reach 1 and a bar of reach s (odd). Every first row still comes back, so the content is the same.
Exact distances over all sheets:

| Sheet | T law | Best two-span | Spans that reach it | Reach of that law |
|---|---:|---:|---|---:|
| 8 x 4 | 12 | 12 | 1 | 2 |
| 16 x 8 | 40 | **48** | 7 | 7 |
| 32 x 16 | 128 | **160** | 7, 9, 15 | 14 or 15 |

Other spans can be worse (16 x 8 with span 3 or 5: 28). The wide bar is no more local than the doubling laws.

## 6. The outside claims, checked

| Claim | Found here |
|---|---|
| The doubled Ts are laws of the same sheets, at no cost in bytes | Yes, checked on every size |
| The T law's stuck losses peel under them | Yes, all 93 |
| 16 x 8: smallest stuck loss 40 = d (shown by sampling there) | Proved: 40 |
| 32 x 16: random losses healed in 100 % at 432 of 512 | 2,000 of 2,000 at 432; 1,900 at 448 |
| Wrong cells: 32 x 16 mends 96 (100 / 100) | 1,000 of 1,000 at 96 and at 104 |
| 64 x 32 mends 448 (40 / 40) | 300 of 300 up to 512 |
| 128 x 64 mends 2,293 (10 / 10), cliff at 30 % | 2,304 in 98 of 100, 2,432 in 2 of 100 |
| "1.5 times past d/2" | For random damage only; 50 placed cells beat it on 32 x 16 |
| Two-span 16 x 8 [1, 7]: d = 48 | Yes, exact |
| Two-span 32 x 16 [1, 9]: d about 172 (upper bound) | **No: exactly 160** |
| Density-evolution thresholds | Not checked; that method assumes no short loops, and a grid is full of them |
| Reed-Muller, Kerdock and expander codes | Not built; they leave the sheet of neighbours altogether |

## How it was checked

- Two full runs give byte-identical results.
- An independent Python program (`oracles/check_dyadic.py`) uses other methods throughout: polynomial gcd for the free
  bits, its own basis, the laws derived again by squaring the polynomial, weights of all sheets up to 18 free bits, every
  stuck loss checked against every law, its own cell-by-cell search, regrowth by sweeps, rank for what can be known, the
  vote again with numpy on the wrong cells alone, two-span distances by numpy. It also compares the T law's results with
  the sealed holotsugi-scale receipts. Figures are in the receipt.
- Unit tests, and planted faults (one line broken at a time, each must be caught).
- The 32 x 16 doubling result was run twice, the second time from the sealed source: same answer, same 266,900,897,429
  looks (`receipts/deep_32x16.txt`).

## Limits

- Exact stuck sizes only where stated; 111 sizes are open and 32 x 32 is open.
- The vote is one simple rule. Better local rules may do better; the best reader was run only up to 16 free bits.
- Placed attacks used one kind of placement (inside the lightest sheet). A cleverer adversary may need fewer cells.
- The doubling laws need wiring across half the sheet. Whether that counts as "local" depends on what the cells are.
- The QST part (following a byte that changes) was not combined with the doubling laws.

## Files

`src/` the library (the grid code is copied from holotsugi-scale, which stays sealed), `cli/` the study, `tests/`,
`oracles/check_dyadic.py`, `trials/planted_faults.py`, `trials/deep/` the long search, `receipts/` the results.
Run `build-holotsugi-dyadic.ps1` to build, run, check and seal (about 25 minutes).

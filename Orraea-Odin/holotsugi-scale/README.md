# holotsugi-scale: what happens when the T law gets bigger

holotsugi (8 bytes) and holotsugi-qst (4 bytes) both live by one law: the four cells of every T, three in a bar and one under
its middle, add up to an even number. This study puts that law on every sheet from 3 x 2 to 32 x 32 cells, with all edges
joined, and measures what each size can hold and how well it heals.

It is a study, not a new creature. Status: proposed / HOLD. Reviewed only by the AI that wrote it.

## 1. A sheet is its first row

The law ties each row to the row above it: every cell is the sum of the three cells above it (the rule called rule 150).
So the whole sheet follows from its first row. But the sheet is joined top to bottom too, so after h rows the first row
has to come back. How many first rows do that is what the sheet holds:

    free bits = degree of gcd(x^w + 1, (x^-1 + 1 + x)^h + 1)        over the numbers 0 and 1

- **Most sizes can hardly live.** 410 of the 930 sizes from 3 x 2 to 32 x 32 keep at most one free bit, and only 224 keep
  three or more.
- **Width brings content, height only repeats.** A sheet holds at most as many bits as it is wide. Once a width has come back
  to its first row, every further row repeats the sheet. The 8-byte holotsugi is exactly the 4-byte sheet written twice:
  8 x 8 is two copies of 8 x 4.
- **Widths of 8, 16, 32 …** hold their full width after half as many rows: 8 x 4 holds 1 byte, 16 x 8 holds 2, 32 x 16
  holds 4. Widths divisible by 3 never come back fully.

So scaling is not stretching. Every size is a different code, and the law decides how much fits.

## 2. How far apart two sheets are

The distance is the fewest cells in which two legal sheets differ. Any loss smaller than that can in principle be refilled,
and any wrong cells fewer than half of it can in principle be recognised. Measured exactly by weighing all 2^k sheets:

| sheet | cells | holds | distance | cells per bit | most any code of this size can have |
|---|---|---|---|---|---|
| 8 x 4 (holotsugi-qst) | 32 | 1 byte | 12 | 4 | 14 |
| 8 x 8 (holotsugi) | 64 | 1 byte | 24 | 8 | 31 |
| 16 x 8 | 128 | 2 bytes | 40 | 8 | 59 |
| 16 x 16 | 256 | 2 bytes | 80 | 16 | 124 |
| 32 x 16 | 512 | 4 bytes | 128 | 16 | 244 |
| 32 x 32 | 1,024 | 4 bytes | 256 | 32 | 500 |

The last column is the Griesmer bound, a ceiling no code of that size can pass. It is not a known best code.

For the widths 4, 8, 16, 32 the distance is the pattern a single lit cell draws over the sheet: 4, 12, 40, 128, which
follows the rule *next = 2 x last + 4 x the one before*. If that keeps going (64 x 32 would give 416), the distance grows
about 3.24 times for every 4 times more cells. So the guarantee grows faster than the content (2 times) but slower than the
size, and the share of cells you may lose shrinks slowly. That continuation is checked only up to 32 x 16.

## 3. Can the neighbours keep up? Only while the sheet is small

Neighbours refill a lost cell when a T is missing only that one cell. A loss gets **stuck** when no T is missing exactly
one of its cells. Every legal sheet's lit cells form a stuck loss, so the smallest stuck loss is at most the distance. The
question is whether it is smaller.

| sheet | distance | smallest stuck loss | what neighbours alone promise |
|---|---|---|---|
| 8 x 4 | 12 | **12**, proved | 11 lost cells, all that could be promised |
| 8 x 8 | 24 | **24**, proved | 23, all that could be promised |
| 16 x 8 | 40 | **36**, proved | 35 of a possible 39 |
| 16 x 16 | 80 | 72 or fewer | at most 71 of 79 |
| 32 x 16 | 128 | 108 or fewer | at most 107 of 127 |

The stuck loss of 36 on the 16 x 8 sheet is a picture of the law itself, nested triangles:

    #...............
    ##.............#
    ..#...........#.
    .###.........###
    ....#.......#...
    ...###.....###..
    ..#...#...#...#.
    .###.###.###.###

Over all 224 sizes with three or more free bits: neighbours reach the full limit, proved, in 22 sizes, none larger than 64
cells. A stuck loss smaller than the distance was found in 115 sizes (14 of them proved smallest). For the remaining 87 the
searches ran out of budget without finding one; there it is open.

So the result of holotsugi, that neighbours refill everything that can be refilled, belongs to small sheets. From 16 x 8 on,
they fall behind, by a tenth at 16 x 8 and by about a sixth at 32 x 16.

## 4. One big body or a colony of small ones?

Same number of cells, same random losses, 2,000 tries each. "Heals" means the neighbours brought every cell back correctly.

**512 cells holding 4 bytes:**

| creature | heals 99 % of losses up to | at 384 lost (75 %) | with all short laws, up to |
|---|---|---|---|
| one 32 x 16 | 368 cells | 1,979 of 2,000 | 464 cells |
| two 16 x 16 | 352 | 1,451 | 448 |
| four 8 x 16 | 320 | 365 | 416 |

**128 cells holding 2 bytes:** one 16 x 8 heals 99 % up to 84 lost, two 8 x 8 up to 72.

**More content, same cells:** sixteen 4-byte bodies (512 cells) hold 16 bytes instead of 4 but heal 99 % only up to 176 lost.

So one big body is stronger than a colony with the same content, and a colony holds more but breaks sooner. It is the
usual trade of a code: strength against content.

"All short laws" uses every law of two, three or four cells that follows from the T (the trick that made holotsugi-qst
work). With them the regrowth matched what can be known at all at every loss tried, except at the very edge (for 32 x 16 at
480 lost, 44 against 453).

## 5. Wrong cells: the neighbours do not get better with size

The doubt rule of holotsugi (cells in the most broken Ts forget and regrow) depends only on how dense the damage is, not on
how big the body is. On 512 cells with 32 wrong, it mended 997 (one 32 x 16), 961 (two 16 x 16), 962 (four 8 x 16) and 911
(sixteen 8 x 4) of 2,000. Bigger brings nothing here.

Reading the whole sheet the hologram way (the nearest of all 2^k legal sheets) gets much better with size. It recognised all
200 tries on 16 x 16 even with 64 wrong cells. But it costs 2^k comparisons: 256 for one byte, 65,536 for two, over four
billion for 32 x 16. That was not run for 4 bytes.

**The two halves scale differently.** Kintsugi's half (local healing) stays the same per cell. Holo's half (global reading)
grows stronger but its price doubles with every bit.

## 6. The hidden laws

The 4-byte creature's trick was to hear laws of four cells that follow from the T. Their number depends on the size because
many of them come from the wrap-around: 280 on 8 x 4 (35 per cell), 1,760 on 16 x 8 (55 per cell), 9,600 on 32 x 16 (75 per
cell). Taller sheets add laws of two cells, because cells that repeat are copies of each other. No sheet of the 198
counted has a law of three cells.

One more observation: in the doubt rule it made no difference whether the most suspect cells doubt first or last. The
results were the same in every recorded case.

## How it was checked

- An Odin program measures everything: free bits by elimination, distances by weighing all sheets (16 threads for 22 to 32
  free bits), smallest stuck losses by a search row by row, a second search cell by cell, and shrinking of random stuck
  losses. Every stuck loss it reports is checked against every T before it is written.
- An independent Python check uses other methods: free bits by polynomial gcd, its own basis, all weights up to 18 free
  bits, small laws by trying all sets, its own cell-by-cell search, regrowth by sweeps, rank for what can be known, and the
  doubt rule on the wrong cells alone.
- The two key results were confirmed by a second search each: 8 x 8 = 24 by the cell-by-cell search alone (17.7 million
  looks, `trials/confirm`), 16 x 8 = 36 by a row search written again, separately, in Python (`trials/rows_check.py`, no
  stuck loss up to 35 in 50.3 million looks). The cell-by-cell search is too slow for 16 x 8; see `receipts/confirm.txt`.
- Deliberate faults were planted one at a time to see that the checks notice them (`trials/planted_faults.py`).

Figures for the run, the checks and the faults are in the receipt and in `receipts/`.

## Limits

- Exact only where it says "proved". For most sizes over 64 cells the smallest stuck loss is an upper bound.
- Random losses and random wrong cells only. Losses aimed at the weak shapes (like the triangles above) are worse.
- The pattern 4, 12, 40, 128 is shown up to 32 x 16. Nothing here proves it continues.
- Following a changing byte through noise (the QST part of holotsugi-qst) was not scaled here. Its rule was tuned to the 13
  laws of 8 x 4, and those laws are different at every size.
- Nobody else has looked at this; novelty is unassessed.

## Files

`src/` the law on any sheet and the measurements, `cli/` the run, `tests/` unit tests, `oracles/` the Python check,
`trials/` the planted faults and the two confirmations. `build-holotsugi-scale.ps1` builds, runs twice, checks and seals.

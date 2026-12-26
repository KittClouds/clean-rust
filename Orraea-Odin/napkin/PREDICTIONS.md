# Predictions, written before the first run

Owner's request, 2026-12-24: "use hephestus and run some of your best theories in a 3 minute factorial sweep".
All numbers below are pencil work. `oracles/judge.py` holds the same numbers and compares. Nothing here is changed afterwards;
what turns out wrong is reported as wrong.

## A. Wiring (432 cells)

A learner has several units; each sees k of v lanes with 2 bits each. The label depends on one bit in each of m lanes. Every
unit tries all its m-bit tables on the same samples, the best one wins. Solved: the right bits and the right table.

Factors: size (7 lanes, 3 seen, 7 units / 8, 4, 14 / 13, 4, 13) x wiring (perfect, ring, new random wiring each time) x m (2, 3) x
function (XOR, AND) x wrong labels (0, 1/8, 1/4, 3/8) x samples (64, 256, 512).

- **A1.** Without wrong labels and with 512 samples the share solved is the share of covered lane groups, to 0.3 points:

| Size | m | Perfect | Ring | Random |
|---|---|---|---|---|
| 7 / 3 / 7 | 2 | 100 | 66.67 | 66.01 |
| 7 / 3 / 7 | 3 | 20 | 20 | 18.36 |
| 8 / 4 / 14 | 2 | 100 | 85.71 | 96.58 |
| 8 / 4 / 14 | 3 | 100 | 42.86 | 64.57 |
| 13 / 4 / 13 | 2 | 100 | 50 | 64.67 |
| 13 / 4 / 13 | 3 | 18.18 | 13.64 | 16.73 |

- **A2.** AND gives the same as XOR there: it is coverage, not a kinship of the Fano plane with XOR.
- **A3.** Nothing uncovered is ever solved, in any cell.
- **A4 (risky).** Coverage and noise do not interact: among covered targets the three wirings solve the same share, to 5
  points, at every noise level and number of samples.

## B. Echoes (144 cells)

One unit slides along time and sees a few steps. The label is the XOR of now and one hidden lag. Factors: cycle (7, 13, 21) x unit
(perfect ruler {0,1,3}, {0,1,3,9}, {0,1,4,14,16} / as many neighbouring steps) x time (wraps round / open) x noise x samples.

- **B1.** Easiest setting, to 0.3 points. Wrapped: perfect 100 always, neighbouring 66.67, 50, 40. Open: perfect only 50 always,
  neighbouring 33.33, 25, 20.

## C. Kintsugi with the law of the Fano plane (224 cells)

Seven cells, each the XOR of the other two on each of its three lines. A cell becomes what most of its lines and itself say.
Against it: seven cells that keep plain copies (3 + 2 + 2). Factors: law x bits per cell (1, 2, 4, 8) x cells lost (0 to 6) x cells
wrong (0 to 3).

- **C1.** Lost only, to 0.3 points: Fano 100 up to three, 80 for four, 0 for five and six. Copies 100, 90.48, 68.57, 34.29, 0, 0.
- **C2.** One wrong cell: Fano always, also with one more lost. Copies 42.86.
- **C3 (risky).** Two wrong cells, none lost: Fano heals 1 - 1/(2^bits - 1): 0, 66.67, 93.33, 99.61, to 0.3 points.
- Everything else in C is open.

## D. The liar and longer codes (20 cells)

N signs (8 to 128), a quarter of them wrong, placed as Apate does or at random; the nearest key wins, ties are drawn. Sign known or
not.

- **D1.** Placed: wrong in 75 % of cases if the sign is unknown, 66.67 % if known, for every N, to 0.3 points.
- **D2.** At random: below 5 % for N = 32 and below 0.1 % for N = 64 and 128.

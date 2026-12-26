# Results: echomantia-a001

All figures are deterministic and rechecked by `oracles/verify_echo.py`, except the timings, which are in
`ECHOMANTIA-A001-RECEIPT.json`.

| Gate | Result |
|---|---|
| EC-G0 hygiene and memory | Pass. 0 floats, `do`, divisions in `src`, or foreign imports; 0 allocations in 10,000 rounds; 0 errors in 100,000 values for each modulus |
| EC-G1 signals | Pass |
| EC-G2 moments and apertures | Pass, with one figure in the brief corrected |
| EC-G3 charts | Pass |
| EC-G4 revision | Pass |
| EC-G5 checker, damage, faults | Pass. 36 of 36 deliberate faults noticed after two harmless ones were replaced |
| EC-G6 timings and documents | See the receipt for whether the host was quiet |

## Signals

- Walls 4, 7 and 11 steps away are heard at ticks 8, 14 and 22, at -512, with nothing in between.
- Finding a pulse at lag 12 in noise of ±600, 500 trials:

| Launched | Single pulse | Coded pulse |
|---|---|---|
| Same peak, 512 | 113 (22.6%) | 491 (98.2%) |
| Same energy, about 262,000 | 113 (22.6%) | 53 (10.6%) |
| Same energy, about 8.1 million | 500 (100%) | 491 (98.2%) |

## Recurrences

| World | Samples | Length | Outcome |
|---|---|---|---|
| Rook 4x4 | 16 | 3 | x³ - 6x² - 4x + 24; next 8 values predicted |
| 6-cube | 16 | 7 | next 8 predicted |
| Ring of 16 | 16 / 24 | 9 | refused / next 8 predicted |
| Ring of 18 | 16 / 24 | 10 | refused / next 8 predicted |
| Torus 2x4x8 | 16, 24 / 32 | 14 | refused / next 8 predicted |

**Correction to the brief.** It gives the 2x4x8 torus a length of 10 and expects a pass at 24 samples. The true length is
14 (the checker confirms this with exact walk counts), so 24 samples can never be enough: at least 29 are needed. The 18-port
ring, whose length really is 10, stands in for the pass at 24.

## Apertures

Rook and Shrikhande look the same through the first four apertures. A localized pulse behind a frozen wall separates them
(trace 12 against 0, 7 probes each). So does the two-point coincidence, (2, 2) against (2, 0), for 2 probes each.

## Charts

On scrambled worlds, every pair of ports has the right label distance and every greedy route is a shortest path:

| World | Dimension | Pairs |
|---|---|---|
| Open 4x4x4 | 9 | 4,096 |
| Torus 4x4x4, 6-cube | 6 | 4,096 |
| Torus 4x8 | 6 | 1,024 |
| Tree of 31 / 64 | 30 / 63 | 961 / 4,096 |
| Two 4x4 tori, one bridge | 9 | 1,024 |

The single bridge between two rooms was found in 50 of 50 trials for rooms of 32+32, 15+15 and 16+32.

## Revision

| World | Change | Repaired | Mean probes |
|---|---|---|---|
| Torus 4x4 | each single cut | 32 / 32 | 3.69 (limit 5.5) |
| | 30 random pairs of cuts | 30 / 30 | 5.77 (limit 8) |
| | 30 random added edges | 30 / 30 | 3.20 (limit 6) |
| | all 496 pairs of cuts | 496 / 496 | 5.78 |
| | all 88 added edges | 88 / 88 | 3.38 |
| | all 2,816 cut-and-add pairs | 2,816 / 2,816 | 5.51 |
| Torus 4x8 | each single cut | 64 / 64 | 4.67 |
| 6-cube | each single cut | 192 / 192 | 8.72 |
| Tree of 31 | each single cut | 30 / 30 | 4.33 |

Mapping the 16-port torus from scratch costs 17 probes.

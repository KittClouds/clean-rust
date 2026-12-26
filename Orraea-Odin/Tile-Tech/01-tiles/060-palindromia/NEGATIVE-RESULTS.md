# PALINDROMIA-a001 negative results

Written by the CLI from the same run as `RESULTS.md`.

## More ticks do not mean more distance

- At 4 ticks the minimum distance is 1, with 56 pairs. The code corrects nothing.
- It falls from 82 at 16 ticks to 81 at 32. From one tick to the next it falls in 101 of 255 steps.
- From 14 ticks on it only wanders between 77 and 86.

## The automaton code is no better than a random one

64 codebooks of 12,870 random words have minimum distance 78 to 86, mean 82.890. The automaton from 14 ticks on has 77 to 86, mean 83.156. The rule scrambles well, but the scan shows no extra coding structure.

## Ordinary linear codes are better

| Code | Words | Minimum distance | Always corrects | Table |
| --- | --- | --- | --- | --- |
| FEISTEL2X2, 16 ticks | 12,870 | 82 | 40 | none, or 411,840 bytes (402 KiB) for the fast decoder |
| Random linear [256, 14] | 16,384 | 96 | 47 | 448 bytes |
| 14 rows of extended BCH [256, 21, 112] | 16,384 | 112 | 55 | 448 bytes |

The BCH rows were added because a random linear code is an easy opponent. For storing data, use the linear code. What the automaton adds is that a word can be run backwards to check it with no table.

## Rules that keep mass make useless codes

- HPP at 16 ticks: minimum distance 2, 411840 pairs.
- BBM at 16 ticks: minimum distance 2, 24036 pairs.
- ROT90 at 16 ticks: minimum distance 2, 15644 pairs.
- CRITTERS at 16 ticks: minimum distance 2, 411840 pairs.

Two flipped bits can turn one valid word into another.

## The decoder can be wrong, and the origin check can be fooled

Origins 6043 and 7045 are 82 bits apart at 16 ticks. Flipping bits of the first along the way to the second:

- 41 flips: an exact tie, refused.
- 42 flips: the decoder returns 7045 and reports a repair. It is the wrong origin.
- 82 flips: the word is 7045's own codeword. The origin check accepts it as undamaged. No test that looks only at the word can tell.

The guarantee is for at most 40 flipped bits. Beyond that, random damage was always refused here, but aimed damage is not.

The radius also refuses answers that were right: with 60 random flips the nearest codeword was the true one in 1000 of 1000 trials, and all were refused.

## The query saving is mostly from skipping useless cells

Greedy choice reads 3.311 times fewer cells than a random order over all unseen cells. Against a random order over cells that still matter it saves nothing: 1.870 reads against 1.838. These fibers are small (mean 3.540 candidates), so there is little for a clever order to win.

## Limits of the module

- Greedy choice is the best next question, not a proven shortest series.
- More than 14 missing cells is refused without a search (`FLAG_NOT_ENUMERATED`).
- Receipts and the store digest find damage. They are not signatures: anyone can recompute them. `journal_replay` catches false contents by rebuilding the history.
- The Python verifier shares no formulas with the Odin code, but the same AI wrote both.

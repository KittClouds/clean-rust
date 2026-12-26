# PALINDROMIA-a001 results

Status: proposed, HOLD. Review: AI only, by the author. Written by the CLI from one deterministic run; timings are in `PAL-A001-RECEIPT.json` because they change from run to run. Read `NEGATIVE-RESULTS.md` with this.

## Engine

| Check | Result |
| --- | --- |
| Packed engine against the independent scalar grid | 0 mismatches in 3200 ticks (5 rules, 20 worlds, 32 ticks) |
| 1,000 ticks forward, then 1,000 back | 0 wrong bits in 250 worlds (50 per rule) |
| BBM collision gate, four inputs, 6 ticks | correct, and exactly reversible |
| BBM mirror, particle returns along its own path in 7 ticks | correct |

Ticks out of 10000 per rule at which a quantity changed:

| Rule | Mass, one tick | Mass, two ticks | Even-cell parity | Momentum |
| --- | --- | --- | --- | --- |
| HPP | 0 | 0 | 0 | 0 |
| BBM | 0 | 0 | 0 | 9927 |
| ROT90 | 0 | 0 | 4918 | 9968 |
| CRITTERS | 9600 | 0 | 0 | 9924 |
| FEISTEL2X2 | 9628 | 9565 | 4930 | 9978 |

Every promise in the contract masks is kept. CRITTERS also keeps the even-cell parity, which its mask does not claim; the mask was left as chartered.

## All 65,536 states of a 4x4 torus

| Rule | Longest cycle, in two-tick units | Number of cycles |
| --- | --- | --- |
| HPP | 10 | 25782 |
| BBM | 46 | 14006 |
| ROT90 | 106 | 16278 |
| CRITTERS | 54 | 10686 |
| FEISTEL2X2 | 14546 | 92 |

## Minimum distance of the FEISTEL2X2 origin code

Exact, over all 82812015 pairs of the 12,870 codewords at each horizon.

| Ticks | Minimum distance | Pairs at it | First pair | Bits always correctable |
| --- | --- | --- | --- | --- |
| 4 | 1 | 56 | (363, 4798) | 0 |
| 8 | 12 | 2 | (2923, 6483) | 5 |
| 14 | 83 | 1 | (4107, 5331) | 41 |
| 16 | 82 | 1 | (6043, 7045) | 40 |
| 27 | 86 | 5 | (423, 10676) | 42 |
| 32 | 81 | 1 | (4627, 10700) | 40 |
| 64 | 84 | 1 | (1987, 12167) | 41 |

The charter uses 16 ticks. A scan of every horizon from 1 to 256 found two better settings: 14 ticks already gives 83 with less work, and 27 ticks gives the highest value seen, 86.

## Recovery at 16 ticks, radius 40

1000 random origins per row, flipped bits chosen at random. The linear code carries the same message with the same number of flips, radius 55.

| Flipped bits | Automaton: right | wrong | refused | Linear BCH: right | wrong | refused |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 1000 | 0 | 0 | 1000 | 0 | 0 |
| 1 | 1000 | 0 | 0 | 1000 | 0 | 0 |
| 2 | 1000 | 0 | 0 | 1000 | 0 | 0 |
| 5 | 1000 | 0 | 0 | 1000 | 0 | 0 |
| 20 | 1000 | 0 | 0 | 1000 | 0 | 0 |
| 40 | 1000 | 0 | 0 | 1000 | 0 | 0 |
| 41 | 0 | 0 | 1000 | 1000 | 0 | 0 |
| 60 | 0 | 0 | 1000 | 0 | 0 | 1000 |
| 81 | 0 | 0 | 1000 | 0 | 0 | 1000 |
| 100 | 0 | 0 | 1000 | 0 | 0 | 1000 |

Flips aimed along the closest pair, from origin 6043 towards 7045:

| Flipped bits | Verdict | Origin given |
| --- | --- | --- |
| 0 | OK_ORIGIN_VALID | 6043 |
| 40 | REPAIRED_WITHIN_RADIUS | 6043 |
| 41 | REFUSED_AMBIGUOUS_TIE | none |
| 42 | REPAIRED_WITHIN_RADIUS | 7045 |
| 82 | OK_ORIGIN_VALID | 7045 |

## Missing cells

BBM, 8x8 vault, 12 ticks, 14 cells not seen. 1004 worlds gave 200 with more than one possible origin (largest 14). The true origin was always among them (0 failures). Extra cells that had to be read to settle on one origin, on average:

| Choice of the next cell | Cells read |
| --- | --- |
| Greedy minimax (`best_query_bit`) | 1.870 |
| Random, any unseen cell | 6.192 |
| Random, only cells that still tell the candidates apart | 1.838 |

Averaged over every candidate, the greedy choice needs 2.182 reads and the best possible strategy needs 2.180.

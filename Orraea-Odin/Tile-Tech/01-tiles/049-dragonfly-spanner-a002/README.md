# dragonfly-spanner a002

Fixed copy of `dragonfly-spanner`. The original is unchanged. Package name: `dragonfly_spanner_a002`, so both can be linked in one program. This is not claimed to be Dragonfly X II.

| Bug (found by `search-tiles` a001) | Before | Now |
|---|---|---|
| SDS-D1 | A capture between two long gaps walked every path, which grows exponentially, and hit the work limit | Paths with the same captures are walked together. The test case returns all 2,024 matches |
| SDS-D2 | A rule that filled different registers reported the same match twice | Once |

Also tightened: the duplicate check could miss a key held in its overflow table. This was found by reading; no failing case was built for it.

Speed, 100,000 tokens, best of 5, same match counts in both:

| Rule shape | Original | a002 |
|---|---|---|
| two fixed captures | 0.68 ms | 0.66 ms |
| captures with small gaps | 11.23 ms | 2.82 ms |
| repeats inside captures | 2.03 ms | 1.06 ms |
| gaps, no captures | 6.02 ms | 6.12 ms |
| register rule | 15.86 ms | 16.13 ms |

Tests, from `Orraea-Odin`: `odin test dragonfly-spanner-a002/src -o:speed -vet`. The new ones are in `src/regress_test.odin`; the two for the bugs above fail on the original code.
Status: proposed, HOLD. AI-only review.

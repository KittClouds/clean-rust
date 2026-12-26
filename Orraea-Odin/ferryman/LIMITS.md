# Limits and negative results

Numbers come from `LIMITS.json` (fresh seeds, 10 worlds or 20 problems per row) unless noted. Work is in costs read.

## Warm starts
**Repairing an auction never paid.** `op_rent_auction_repair` costs less than half of a cold auction, but more than simply running LAPJV cold, at every drift tried except none:

| Largest move per tick | Warm start | Auction repair | Cold LAPJV | Cold auction |
|---|---|---|---|---|
| 0 | 1,024 | 1,024 | 3,722 | 16,857 |
| 2 | 2,186 | 7,474 | 3,735 | 18,272 |
| 10 | 2,774 | 4,861 | 3,837 | 18,580 |
| 50 | 3,908 | 4,773 | 3,749 | 18,798 |
| 1,000 | 5,309 | 5,309 | 4,285 | 27,905 |

From a drift of 10 on the repair always gave up, and its cost is that of the scan plus a cold LAPJV. No setting of the debt limits tried during development changed the conclusion. Its debt check does what it should: it never bid at a shock. Without the check, repair took up to 617 bids there, and 385,655 in a development version that started at the finest step.

**The warm start stops paying at a drift of about 50** in a square of 1,000, and at a complete change it costs a quarter more than a cold start.

**Replaced rows are harder than drifting ones.** When rows get entirely new costs, a cold start is cheaper from about 8 rows on at n = 32 and about 10 at n = 64. The default only gives up beyond three quarters of the rows, which suits drift; pass `max_free = 8` for replacements. The worst case measured was 1.5 times a cold start at the default, and 2.2 times without a limit.

**Fewer reads are not the same share of time.** The warm start reads 45% fewer costs, but the proof takes the same time for both.

## Assignment
- **n is at most 64**, because rows and columns are bits of one word.
- **LAPJV is no better than the dense Hungarian method at n = 8 and 16** with costs below 1,000. At 64 it reads about a third less on dense costs, and 11 times less with 8 columns per row.
- **Ties are common with small whole numbers.** With costs below 10 and n = 64, 98% of rows differ between optimal answers, so `op_partner` names almost no one. With costs below 1,000 it is about 1%.
- **`ambiguous_mask_u64` says which rows can change, not how many optima there are.**
- `op_partner` answers for the costs of the last solve. It cannot know that they have changed since.
- `evals_u32` leaves out the proof, which reads each allowed cost once more, and several times after an auction.

## Auction
- **It lost to LAPJV on every problem family here**, by 2 to 6 times in reads.
- Work grows slowly with the size of the costs: about 770 bids for costs below 10,000 and 1,200 for costs up to 2 billion, at n = 64.
- The overflow bound follows from an argument about price paths, not from a machine-checked proof. The largest admitted costs were solved in one test.
- The synchronous version runs on one thread. It shows the bidding rule, not a parallel speedup.

## Flow and trees
- Steps grow with the number of sites, not with the mass: about 18, 42, 103 and 227 for 8, 16, 32 and 64 sites on each side. "At most 64 steps" holds for 16 by 16 only.
- Every source can reach every sink. Forbidden routes are not supported; a very high cost works if the total still fits.
- The flow solver always starts cold.
- **Tree distance is not ordinary distance.** Addresses that differ in the lowest bit are as far apart as the tree allows. The result is exact for the tree and says nothing about another metric.
- Weights are fixed when the tree is set up. A relocation takes at most 20 updates at 1,024 leaves; a plan always visits all leaves.

## Receipts and the snapshot
- Changing any one of the eight words of a receipt always breaks the chain. Changing several at once is caught with overwhelming likelihood, not certainty; the chain is not a cryptographic hash.
- The snapshot is protected by SHA-256 against damage, not against forgery: whoever can rewrite the file can compute a new digest.
- The snapshot holds receipts, not states or plans.

## Checks
- The first mutation run missed 7 of 54 faults and two others never ended. Four misses were gaps in the tests, now closed; one showed only in the prices, which are now checked too; two changes were harmless and were replaced, as were the endless ones.
- Work counters are the program's own. The oracle confirms only those of the Hungarian method.
- The gate worlds are mine: the specification's prototype was not available, so its figure of 13,658 against 384 bids could not be reproduced exactly.
- The oracle shares no code with the library, but the same AI wrote both.

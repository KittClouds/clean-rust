# PULSE-DEFERRED-WORK-LEDGER-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-03 · Date: 2026-12-05
Purpose: record, for each policy and workload, the work that was deferred rather than done: what is still pending in the buffer when the run ends, what was cancelled before reaching the base, and what tombstones were left unfolded. Base size 200,000, screening seeds 1–3, mean over seeds. Source: the verify-pass records of `PULSE-SCREENING-CELLS-V01.csv` and `PULSE-BASELINE-RAW-V01.jsonl`.

## 1. Ledger

Columns: pending buffer records at end (live plus tombstones, not yet folded into the base); cancelled removals (work that never reached the base); deletes-trigger rebuilds; rebuilds total.

| Workload | Policy | Pending records at end | Cancelled | Deletes-trigger rebuilds | Rebuilds |
|---|---|---|---|---|---|
| W0 growth | P0 | 0 | 0 | 0 | 40 |
| W0 growth | P1 | 0 | 0 | 0 | 160 |
| W0 growth | P2 | 0 | 0 | 0 | 20 |
| W0 growth | P3 | 12,907 | 0 | 0 | 20 |
| W1 redundancy | P0–P3 | 9,944 | 95,158 | 0 | 0 |
| W2 transience | P0 | 11,069 | 150,000 | 0 | 5 |
| W2 transience | P1 | 11,068 | 120,000 | 0 | 32 |
| W2 transience | P2 | 0 | 200,000 | 0 | 0 |
| W2 transience | P3 | 0 | 200,000 | 0 | 0 |
| W3 revision | P0 | 0 | 0 | 0 | 20 |
| W3 revision | P1 | 0 | 0 | 0 | 80 |
| W3 revision | P2 | 0 | 0 | 0 | 10 |
| W3 revision | P3 | 10,000 | 0 | 0 | 13 |
| W4 retrieval | P0 | 17,977 | 0 | 0 | 1 |
| W4 retrieval | P1 | 2,824 | 0 | 0 | 7 |
| W4 retrieval | P2 | 38,039 | 0 | 0 | 0 |
| W4 retrieval | P3 | 7,860 | 0 | 0 | 1 |
| W5 phase shift | P0 | 80,000 | 0 | 1 | 21 |
| W5 phase shift | P1 | 80,000 | 0 | 1 | 81 |
| W5 phase shift | P2 | 80,000 | 0 | 1 | 11 |
| W5 phase shift | P3 | 83,872 | 0 | 1 | 11 |

Pending records at the end are deferred work that the next rebuild would carry. Cancelled removals are work that was never done. In W1 every policy cancels the same 95,158 removals, because no policy rebuilds.

## 2. What the ledger shows

- **W5 leaves the most deferred work.** At the production deletes ratio (0.30) every policy ends with about 80,000 tombstones pending, which is the deletions that did not reach the 0.30 ratio after the last deletion-triggered rebuild. Those tombstones are not reclaimed by any policy in this workload at 0.30. The policies differ only in how many growth-phase rebuilds they carry. The residue depends on the deletes ratio. The PU-03 sensitivity arms (P1, base 200,000, seeds 1–3, end-of-run pending tombstones) give 8,802 at 0.15 (4 deletion-triggered rebuilds per cell), 80,000 at 0.30 (1) and 20,000 at 0.45 (1). The relation is not monotonic, and the cause is not yet explained.
- **W4 is where policies differ in what they defer.** P2 holds 38,039 records pending and never rebuilds. P0 holds 17,977, P3 holds 7,860, and P1 holds 2,824. A larger pending set is not free: it is re-moved on every mutation (span cost) until a rebuild folds it in. This is the deferred cost the proportional policy is designed to bound.
- **Cancellation is the largest source of avoided work.** W2 cancels 120,000 to 200,000 removals per cell, and W1 cancels 95,158 under every policy. Cancelled work is never merged, so it does not appear in rebuild cost at all.
- **Deferral is bounded by threshold for adds, not for deletes.** The deletes trigger is a ratio of base size, so with a large base the deleted fraction can sit below 0.30 for a long time. At the 0.30 ratio, W5 at 200,000 ends with about 80,000 pending tombstones under every fixed policy: 80,000 of the post-rebuild base of 280,000, about 0.29, just under the 0.30 trigger. Nothing in the adds rule bounds that.

## 3. Consequences for the campaign

- The pending-set figures above are the deferred-work inputs to PU-06's operating envelope. Under P0 at 200,000 and dels 0.30, a pending set of up to about 80,000 tombstones is normal, not a fault. At dels 0.15 the same workload leaves about 8,800 (P1 sensitivity arm).
- W5's residual tombstones are a real gap in the deletes rule at 0.30: it leaves up to 0.30 of the base unfolded. The ratio-dependence above is not a bound either. Whether that is acceptable is a scientific question for review, not one this campaign settles.

## 4. Limits

- Pending counts are end-of-run snapshots, not maxima. Mid-run pending sizes are in the lifecycle file (`PULSE-BASELINE-LIFECYCLE-V01.jsonl`) for P0 only.
- Deletes-trigger counts are per cell and include the adds-driven rebuilds in the same totals, so they are a lower bound on deletion-driven consolidation.

# PULSE-BYTE-PRESSURE-DISCRIMINATION-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-04 · Date: 2026-12-06
Question: can the byte measures separate configurations that the pre-registered work measures (A-02: merged keys plus span moves) cannot separate? If so, which byte measures do it, and does it change the selection?

Status: ai-only, exploratory evidence. Not human-adjudicated.

## 1. Result in one table

| Configuration family | Separated by work (A-02)? | Separated by bytes? | Byte measure that separates them |
|---|---|---|---|
| Six compaction arms (floor × ratio) | No. All 36 cells identical to production in every arm. | Yes | Bytes copied (1.35 M to 4.59 M), bytes reclaimed (4.06 M to 4.59 M), copied per reclaimed byte (0.33 to 1.00) |
| Deletes ratio 0.15, 0.30, 0.45 (P1) | Yes. Work totals 32.1 B, 50.1 B and 69.2 B. | Yes | Mean live arena length (53 K, 151 K and 76 K bytes). Mean data capacity (181 K, 277 K and 456 K bytes). |
| Policies P0–P3 (screening) | Yes. P1 is best by work. | Yes | Mean live arena length and data capacity differ by policy, and are reported in `PULSE-RESOURCE-BOUNDARY-RECEIPTS-V01.json`. |

## 2. Compaction arms: byte measures discriminate, work does not

- The work measures cannot rank the six compaction arms. They are identical in every cell.
- The byte measures rank them. Copied bytes fall by 70% at ratio 3:4. Reclaimed bytes fall by 11%.
- These are two different trade-offs. The 3:4 rule copies fewer bytes and reclaims fewer. The 1:2 rule copies more and reclaims more. Which is preferred depends on a cost weighting between bytes copied and bytes held. The campaign does not fix that weighting, and the pre-registered measures do not include it.
- The floor (1024, 4096, 16384) does not separate the arms at ratio 3:4. At ratio 1:2 the floor changes the compaction count (94 to 115, about 22%), but copied bytes move only from 4.52 M to 4.59 M (about 1.6%).

## 3. Deletion arms: byte measures discriminate, and show the cost of holding bytes

- Mean live arena length at ratio 0.15 is 53 K bytes, against 151 K at 0.30. The buffer holds less live data because more tombstones are folded in sooner.
- Mean data capacity is 181 K bytes at 0.15, 277 K at 0.30 and 456 K at 0.45. The capacity is the allocation held after rebuilds (see `PULSE-CAPACITY-RETENTION-REPORT-V01.md`).
- So the deletion arms separate on the byte axis in the same direction as on work. A lower ratio holds fewer bytes. But 0.45 holds more capacity than its live length would suggest, and the work measures do not show that.

## 4. What the byte measures do not show

- Byte counts are not times. A copied byte and a span move are not converted into a common cost here.
- Compaction is not in the A-02 work sum, so a compaction-sensitive comparison needs a weighting that the directive leaves open.
- Peak arena bytes during a run are not sampled. Only end-of-run values and P0 checkpoints are available.

## 5. Effect on selection

- Under amendment A-03 the selection is made on the screening matrix and the responsiveness gate, not on byte measures. The byte measures therefore do not change the selected policy.
- They do change what reviewers should weigh. A lower deletes ratio, or a stricter compaction ratio, reduces held bytes. In the current data each also changes work or the reclaim pattern in a specific workload, and those effects need review.

## 6. Limits

- All comparisons are at base 50,000 and 200,000 with P1 (for the sweep) and the four screened policies (for the policy comparison).
- The compaction-identity check in `PULSE-ARENA-RECLAMATION-ATLAS-V01.md` section 5 is partly resolved in `PULSE-W1-W2-COMPACTION-INVESTIGATION-V01.md`. The byte totals for W1, for W2 at base 200,000 and for the ratio 0.45 arm are explained by identical control paths. The byte totals for W2 at base 50,000 under ratio 0.15 remain provisional.

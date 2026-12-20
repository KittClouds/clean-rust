# PULSE-RECONSTRUCTION-ECONOMICS-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-03 · Date: 2026-12-05
Question: what does a rebuild cost, what does a buffered mutation cost, and how does the adds threshold trade one against the other?

Source data: `PULSE-SCREENING-CELLS-V01.csv` (P0–P3, screening seeds). Per-operation figures use `ops = 2 × base`.

## 1. Two cost terms

- **Rebuild cost** (`rebuild_keys_merged`): each rebuild writes the whole base plus the buffer through the FST builder, so its cost is proportional to base size N and buffer size B. Total rebuild cost is `rebuilds × N` to first order.
- **Buffer cost** (`span_moves`): each applied mutation records the buffer size before it runs. Inserting into the sorted span vector moves on the order of that many records. Total buffer cost is roughly `mutations × average B`.

A rebuild empties the buffer, so buffer cost rises with the threshold (bigger buffer per mutation) while rebuild cost falls (fewer rebuilds). The threshold sets where the two balance.

## 2. Measured per-operation figures, base 200,000 (mean over seeds)

Per operation, rounded.

| Workload | Policy | Rebuilds | Merged keys / op | Span moves / op |
|---|---|---|---|---|
| W0 growth | P0 | 40 | 40.5 | 5,000 |
| W0 growth | P1 | 160 | 160.5 | 1,250 |
| W0 growth | P2 | 20 | 20.5 | 10,000 |
| W0 growth | P3 | 20 | 19.9 | 9,624 |
| W3 revision | P0 | 20 | 11.0 | 10,000 |
| W3 revision | P1 | 80 | 41.0 | 2,500 |
| W3 revision | P2 | 10 | 6.0 | 20,000 |
| W3 revision | P3 | 13 | 7.5 | 14,750 |
| W5 phase shift | P0 | 21 | 16.6 | 28,500 |
| W5 phase shift | P1 | 81 | 61.5 | 26,625 |
| W5 phase shift | P2 | 11 | 9.1 | 31,000 |
| W5 phase shift | P3 | 11 | 8.8 | 34,021 |

## 3. Reading

- **Growth.** Span cost per operation tracks the buffer's average size: about 5,000 for P0 (buffer climbs to 10,000), 1,250 for P1 (2,500), 10,000 for P2 (20,000). Rebuild cost moves the other way: P1 merges 160 keys per operation, P2 merges 20. At this base size the buffer term dominates, so P1 wins on the sum, but the rebuild term is what drives P1's pause (see `PULSE-POLICY-SCREENING-ATLAS-V01.md` section 5).
- **Revision.** The same trade-off holds. Revision removes a base key and inserts a fresh one, so both terms grow with the number of operations. The proportional threshold (P3) lands between P0 and P2 on both terms.
- **Phase shift.** The deletion-heavy second half triggers a deletion rebuild rarely: exactly one per cell under P0, P1 and P3 at both sizes, and under P2 at 200,000. P2 at 50,000 triggers two per cell. The rest of W5's rebuilds come from the growth phase. Span cost is the largest single term in the campaign, at 28,500 to 34,000 per operation.

## 4. Where the threshold stops mattering

Under W1 most mutations are no-ops or cancellations, so the buffer never reaches the adds threshold for any policy. P0–P3 produce identical buffer behaviour there (identical arena lengths and compaction counts at 200,000, seed 1), so the threshold is irrelevant to W1. W1's cost is dominated by compaction and cancellation, not by policy.

W4 is different. Its 10% mutations reach the threshold under some policies and not others, so the policies diverge. At 200,000 (seed 1) P0 rebuilds once, P1 seven times, P2 never, and P3 once. Their arenas also differ: 218,417 bytes under P0, 33,446 under P1, 458,225 under P2 and 94,904 under P3. The threshold does matter for W4, and the difference shows up in the arena, not in compaction.

## 5. Implication for selection

The sum-based regret ranks P1 first because span moves dominate at these sizes. That is a property of the measured sizes and of the equal weighting in A-02. The rebuild term grows with N, while the buffer term grows with the threshold. At base sizes far above 200,000 the rebuild term may take over and reorder the ranking. That extrapolation is not measured here and is not claimed.

## 6. Limits

- Proxies are counts, not bytes or nanoseconds. A span move is a 12-byte record shift; a merged key is one builder write plus one allocation. They are not weighted by their true cost.
- Wall-clock rebuild time is recorded (`rebuild_duration_micros_sum`) but not used for selection.

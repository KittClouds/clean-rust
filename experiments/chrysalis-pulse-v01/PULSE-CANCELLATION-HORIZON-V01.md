# PULSE-CANCELLATION-HORIZON-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-03 · Date: 2026-12-05
Question (directive, CH-G9 side question): does the timing of consolidation reduce total lifetime computation, by letting transient keys be cancelled before they are merged into the base?

Workload: W2 (transience). Each arrival lives 1–64 ticks with probability 0.6, or 5,000–50,000 ticks with probability 0.4. Arrivals are one per tick. Base keys are never removed. Source: `PULSE-SCREENING-CELLS-V01.csv`, `PULSE-BASELINE-RAW-V01.jsonl`.

## 1. Definition used

A **cancellation** is a removal that finds its key still in the mutation buffer, so the buffer span is deleted and nothing reaches the base. The **cancellation horizon** is the point beyond which a transient key is likely to outlive the buffer without a rebuild. Under W2 the horizon is set by the buffer's steady-state population, because a rebuild occurs only when the live count reaches the policy's threshold.

The campaign measures the horizon indirectly, through which policies rebuild at all.

## 2. Results (mean over seeds 1–3)

| Base | Policy | Rebuilds | Cancelled | Cancelled / removals | Merged keys (M) | Span moves (M) | Sum (M) |
|---|---|---|---|---|---|---|---|
| 50,000 | P0 | 1.0 | 40,000 | 80% | 0.06 | 640.8 | 640.9 |
| 50,000 | P1 | 8.0 | 30,000 | 60% | 0.48 | 226 | 226.5 |
| 50,000 | P2 | 0 | 50,000 | 100% | 0 | 734 | 734.0 |
| 50,000 | P3 | 4.0 | 33,489 | 67% | 0.24 | 362 | 362.2 |
| 200,000 | P0 | 5.0 | 150,000 | 75% | 1.13 | 4,217.6 | 4,218.7 |
| 200,000 | P1 | 32.0 | 120,000 | 60% | 6.87 | 986.9 | 993.8 |
| 200,000 | P2 | 0 | 200,000 | 100% | 0 | 4,053.8 | 4,053.8 |
| 200,000 | P3 | 0 | 200,000 | 100% | 0 | 4,053.8 | 4,053.8 |

Span values at 50,000 for P1 and P3 come from the screening CSV (226 and 362 million). The merged-key figures are in the same CSV.

## 3. Reading

**The buffer population saturates near 11,000.** Under this lifetime mix the live population grows to roughly 11,000 and holds there. P0 (threshold 10,000) is just above that ceiling and rebuilds repeatedly. P2 (threshold 20,000) and P3 at 200,000 (threshold 15,000) are never reached, so they never rebuild. P3 at 50,000 (threshold 3,750) does rebuild.

**Deferring consolidation past the horizon removes all merge work.** P2 and P3 at 200,000 merge zero keys. Every transient key is cancelled before any rebuild, which matches the directive's question. The merge work saved is 1.13 million keys (P0) at 200,000.

**But the saving is small against buffer cost.** At 200,000, P2's summed work proxy (4,054 million) is about 4% below P0's (4,219 million). The span moves that remain while the buffer holds ~11,000 pending records are the dominant term. Deferral does not remove them.

**The lowest summed work proxy comes from a smaller buffer, not from deferral.** P1 consolidates often, merging 6.87 million keys, but its buffer stays near 2,500 and its span-move proxy falls to 987 million. Its summed proxy (994 million) is about 4.1 times smaller than P2's. At 50,000 the same pattern holds: P1 sums to 227 million against P2's 734 million.

**So the answer is conditional.** Delaying consolidation past the cancellation horizon does reduce the merged-key proxy to zero, as the directive anticipated. Whether the summed work proxy (merged keys plus span-move proxy) falls depends on the span-move proxy incurred while the pending population is held. In this workload it does not: the span-move term outweighs the merge term, and a more frequent consolidation policy (P1) gives the lowest summed proxy. Both terms are deterministic counts from the instrument. Neither is a measured physical movement or a measure of total computation.

## 4. Limits

- The horizon is a property of this lifetime mix (60% short, 40% long, uniform within each class). A different mix moves the population ceiling and therefore the horizon. The result is not general.
- Cancellation counts here are per removal. A removal that finds its key already in the base becomes a tombstone and is counted under deletes, not cancellations, so the two categories are disjoint.
- The proxies count records, not bytes or time.

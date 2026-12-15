# Slipstream global admission and survivor contract V01

## Exact global selection

Each window contributes candidates to the same bounded survivor mechanism. Candidate eligibility, Tier-1 counts, optional Tier-2 backfill eligibility and the pool bound are accumulated across the full document population. The global survivor order is score descending, then internal document id ascending, matching the dense path. Per-window top-k menus are not treated as the final result.

The pre-traversal pool bound is the existing native bound, subject to the Slipstream configured cap and window capacity. An over-cap request is refused before consuming postings. No pruning approximation or new scoring formula is introduced.

For tiered acquisition, the implementation first computes population-wide tier counts. It then admits the same bounded Tier-1 prefix and uses Tier-2 only to fill the existing target and slot bounds when the total Tier-1 population is insufficient. Suppression counters and quality gates remain tied to the same global decision.

## Survivor-row lifetime

When a candidate enters bounded survivor state, the exact winner row needed by downstream structural scoring and evidence delivery is retained. Local window rows are reusable only after the document has been evaluated and either its selected data has been retained or it is not part of the bounded survivor set. Downstream scoring, ranking and packing continue through the native readers.

## Validation boundary

Executed controls cover cross-window ties, query reuse, width changes, partial final windows, empty and refused queries, Tier-2 backfill, and exact dense/window output parity. The separate deliberate-defect test mutates observations to confirm that the comparison oracle detects selected ordering, candidate, stale-result and score-bit faults. It is an oracle-sensitivity check, not an injected production-kernel mutant campaign.

## Unsupported and incomplete states

V3 inventory and competitive-scheduler modes are explicitly refused by the windowed entry point. Complete touched-document inventory is disabled by default and marked incomplete; enabling it incurs population-proportional storage and is measured separately. This contract does not imply complete diagnostic enumeration when the opt-in capture is off.

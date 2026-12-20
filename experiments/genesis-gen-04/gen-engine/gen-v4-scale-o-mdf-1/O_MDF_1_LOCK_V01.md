# O-MDF-1 lock (V01, as executed)

**Authority:** OWNER:GO (O-MDF-1 directive, Lock V01), issued after Scientist 2 concurrence.
**Parent:** O-SEL-1 (`research:run:genesis-v4-scale-o-sel-1:bounded-selection:20261201T235342Z`), dual-scientist review closed (Scientist 1 disposition recorded; Scientist 2 concurrence granted).
**Isolated tree:** `experiments/genesis-gen-04/gen-engine-scale-o-mdf-1/` (copy of the O-SEL-1 tree; O-SEL-1 tree unmodified).
**Canonical integration:** NOT AUTHORIZED.

## Scientist 2 implementation notes (adopted)

1. **Zero-extra-stamp duplicate prevention.** A (document, group) slot is written only during its group. The group list receives a document when its slot transitions from `None` to non-None, checked immediately before the write on the additive and the non-additive path. No `group_stamp` array is allocated. Literal-first skips do not write and do not enter the list.
2. **Pre-registered regime divergence hypothesis.** Recorded before execution:
   - Favorable target (10K mixed and 100K mixed): 97.4% of touched documents (8,210 of 8,429 at 10K; 82,969 of 85,264 at 100K) reach the historical minimum-df test and scan all 8 group slots (65,680 slot reads at 10K) while about 2.1 slots are occupied (17,413 group-final folds at 10K). MDF-1 is expected to remove roughly 72% of winner-kind slot reads, with small eager cost (about 2.6% of folds on Tier-1 documents).
   - Eager-fold risk (10K ubiquitous): 65.7% of touched documents (6,571 of 9,998) are Tier-1 and never reach the min-df test, yet MDF-1 folds all 53,724 group winners (about twice the 27,419 historical slot reads). Net gain on mixed alongside flat or regressive timing on ubiquitous would be an informative physics result, not a failure.
3. **Canonical identity anchor.** Pre-run verification: 25 of 25 per-file SHA-256 against the trusted FOB manifest `experiments/genesis-gen-04/gen-engine/fob-v4/FOB_V4_CANONICAL_IDENTITY_PRE.json`. Post-run verification uses the same anchor. The irreproducible legacy aggregate label is not used as a gate.
4. **Warm-buffer accounting.** Initial (`with_capacity`) and post-warm-up retained capacities are measured for `elig_cands`, `pool_cands`, `v3_inventory` (SEL0 only), `doc_min_df`, and `group_docs` on SEL0 (S1c), MDF-0 (O-SEL-1) and MDF-1.

## Mathematical contract (historical, preserved)

`min_df(d) = min over non-None final winner kinds of winner_df(kind)`; `usize::MAX` sentinel; no matched winner gives `f32::INFINITY`; otherwise `min_df as f32 / n` with `n = external_ids.len().max(1) as f32`. The fold changes how the minimum is obtained, not its meaning. The eligibility short-circuit order, coverage floor, visible-coverage test, tier assignment, acquisition scores and counters are unchanged.

## Arms and build features

| Arm | Build | Authoritative eligibility |
|---|---|---|
| MDF-0 | no features (O-SEL-1 behaviour) | historical scan |
| MDF-S | `mdf_shadow` (implies fold and counters) | historical scan; fold compared with every touched document |
| MDF-1 | `mdf_fold` | folded minimum |
| Control | `mdf_shadow,mdf_defect_transient` | historical scan; deliberately defective transient fold must be detected |
| Counters | `mdf_counters` (MDF-0), `mdf_fold,mdf_counters` (MDF-1) | diagnostic only |

Principal timing builds (MDF-0, MDF-1) contain no shadow comparisons and no counters.

## Prohibited

Transient fold of intermediate winners (the defective control exists only to be detected). Per-query observation caching. Ordinal encoding. Singleton specialization. Active-width or touched-only transformation. Acquisition pruning. Windowing. Index compression. Capacity-128. Neural computation. Phase II. Canonical modification. Automatic promotion. Access to original gate4, G0-T2 or protected populations.

## Identity and scope

Historical unit and gate tests, the O-SEL-1 oracle tests, golden verification (7,120, zero mismatches), full menu and delivery parity, complete lazy-observation parity, competitive certificate parity, historical refusals, and the telemetry ABI remain required. The historical 7,200-assertion count is not claimed.

## Pre-registered timing decision rule (fixed before any MDF-1 timing run)

- Protocol: three process repeats per build with rotated build order (repeat 0: mdf0,mdf1; repeat 1: mdf1,mdf0; repeat 2: mdf0,mdf1) and arm rotation; five sweeps per process; regime statistic is the mean over five arms of per-arm acquisition p50; reduction = (MDF-0 minus MDF-1) / MDF-0; regime reduction = median of three repeat reductions.
- Thresholds: S1c REPLICATE_VARIABILITY locked values for moderate 10.5%, mixed 3.6%, ubiquitous 6.0%, rare 21.6%. For 100K mixed (no locked value): threshold equals the contemporaneous MDF-0 repeat spread, (max minus min) over median of the three repeat values.
- RESOLVED_IMPROVEMENT: median reduction exceeds threshold and at least two of three repeats are positive.
- RESOLVED_REGRESSION: median reduction below minus threshold, at least two of three repeats negative, and candidate spread not above threshold.
- MEASUREMENT_INCONCLUSIVE: candidate spread above threshold and |median| above threshold.
- NO_RESOLVABLE_IMPROVEMENT: otherwise.
- Net effect, not shortened eligibility scan, determines disposition. Eligibility-stage and fold costs are reported separately.

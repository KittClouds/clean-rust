# GEN-V4-SCALE-S1c: next-flight proposal and first authoritative optimization contract

**Status:** proposal only. Not authorized, not executed. No promotion. Stop for dual-scientist review.
**Basis:** `V4_SCALE_S1C_FINDINGS_V01.md`, `V4_SCALE_S1C_OPPORTUNITY_MATRIX_V01.json`, and the verified S1c counts and shares.

## 1. Why this, and not another metrology flight

The S1c findings close the metrology the directive asked for, with one exception: the scan stage, which combines touched iteration, candidate construction and min-df, cannot be split without per-call instrumentation. The directive forbids that instrumentation and says not to require another general metrology flight for an unresolved attribution. The attribution does not need to be resolved to choose the first optimization. It needs a candidate whose target cost is timed directly.

Only one candidate meets that bar: the **pre-scoring `sort_unstable_by`** in `v3_build_pool`. It is timed as its own sub-boundary, it is 16.4% of moderate and 17.6% of ubiquitous acquisition, and it sorts 1.2k to 6.6k eligible candidates to keep 150. Its ordering is a total order, so an exact replacement can be stated and checked.

## 2. Recommended first authoritative optimization: O-SEL-1

**Name:** exact top-K selection with lazily materialized full inventory.

**Current behaviour.** In the tiered branch, `v3_build_pool` sorts all eligible candidates by `(tier ascending, score descending by total_cmp, document ascending)`. It then records `v3_inventory` and `doc_prerank` for every eligible document. It truncates to the acquisition cap K_A and then to the structural depth. Structural scoring and `v3_finish_scoring` read `doc_prerank` only for scored documents, all of which are in the top prefix.

**Proposed behaviour.**
1. Select the first P = min(eligible, K_A) elements under the same total order with partial selection, then sort that prefix. Structural depth is applied to the sorted prefix as before.
2. Set `doc_prerank` for prefix documents from their index in the sorted prefix. For prefix documents this equals their index in the full sorted order, because the order is total.
3. Do not build `v3_inventory` or `doc_prerank` for non-prefix documents on the retrieval path. Build them through a separate function, called only when the comprehensive observation path requests them, using the same comparator on the full eligible set. The observation output is then identical when requested.

**Invariants that must hold.**
- The comparator is a strict total order because document identifiers are unique. Selection therefore has a unique answer.
- Candidate identities, score bits, candidate ordering, menu identities and ordering, packed identities and delivery order, and historical refusals are identical to S1c C0 on every population.
- Comprehensive observation output, when requested, is identical to the S1c C0 full inventory.
- `StageTelemetry`, cap-32 query semantics, the competitive certificate and the historical golden path are unchanged.

**Scope exclusions.** The `Continuous` admission branch is not changed unless the owner adds it (section 5). The min-df, singleton, Q1-as-pruning, windowing and compression candidates are not part of this flight.

## 3. Measurement and acceptance

**Build pairs.** Build the S1c C0 reference and the O-SEL-1 build from the same tree, with the same features, in separate target directories. Timing uses the S1c protocol: three process repeats with rotated build and arm order, five sweeps each, on the same host.

**Parity gates (all must pass, or the change is rejected).**
- Retrieval digests equal between S1c C0 and O-SEL-1 on R23 titled, S01, LONGPROSE, SCALE 10K moderate, mixed, ubiquitous and rare, and SCALE 100K mixed preflight. Zero mismatched rows.
- Comprehensive observation digests equal when requested.
- `gen-golden verify` reports zero mismatches (the S1c result was 7,120 checked).
- `cargo test --release` passes every suite listed in S1c section 5.
- The historical 7,200 assertion count is recounted if the owner asks for it. A passing parity test is not a recount.

**Timing gate (pre-registered).** O-SEL-1 counts as a time improvement on a regime only if the reduction in acquisition p50 is larger than the repeat-level spread of the C0 reference (the C0 range from `V4_SCALE_S1C_REPLICATE_VARIABILITY_V01.json`) and the sign holds in at least two of three repeats. Otherwise the result is reported as no resolvable improvement.

**Expected bound.** The sort share bounds the attainable saving: about 16% on moderate, 18% on ubiquitous, 4% on mixed and 3% on rare. Selection costs a linear pass over eligible candidates, so the net saving will be smaller than the bound. This flight reports the net saving, not the bound.

**Reported outputs.** Repeat-level acquisition p50 for both builds, the sub-stage share of the selection and prefix sort, the new work counts (elements compared, prefix length, lazy inventory calls on the retrieval path, which must be zero), and the parity result for each population.

## 4. Stop conditions

- Any parity mismatch: stop and report. Do not tune the change to pass.
- Any lazy inventory call on the retrieval path: stop. This would mean the retrieval path still needs the full order.
- A timing result that does not clear the pre-registered gate: report it as unresolved. It is not a failure of the parity contract.

## 5. Decisions required from the owner before O-SEL-1 starts

1. **Lazy inventory.** Confirm that the comprehensive observation path may compute the full inventory on request, without changing the observation contract's definition of `v3_inventory`. The S1 observation contract v02 says the historical `v3_inventory` is not redefined as a bounded prefix. The lazy path keeps it complete, but a reviewer should confirm that this satisfies the contract.
2. **Continuous admission.** Decide whether the `Continuous` branch is in scope. The measured shares are for the tiered branch, which is the one used by the measured arms.
3. **Scientist dispositions.** Record the Scientist 1 and Scientist 2 dispositions on S0, S1a, S1b and S1c. None is recorded in any artifact.

## 6. What comes after O-SEL-1 (not authorized)

- **Min-df fold.** Its own isolated experiment, with an exact incremental maintenance rule and a shadow check against `min_df_ratio` before any authoritative use. The S1c counts (2.4k to 83k min-df calls per query) justify it, but its time share must be measured as a fold experiment, since it is not separable inside the scan.
- **Singleton specialization.** Rank 3. The S1c counts show no competition on singleton groups, but the writes and resets remain. Expect a small effect, and test it only after O-SEL-1 has a clean baseline.
- **Traversal substage split.** Only if the singleton and min-df results need it. It is a separate metrology question, not a prerequisite for O-SEL-1.
- **Deferred:** windowed traversal, exact acquisition pruning, lossless index representation (index-only measurement first), W1 as a time optimization, O2, and O1 as a time claim.

## 7. Not in this proposal

No authoritative O1, singleton specialization, min-df fold, Q1 or Q2 as a pruning rule, active-width or touched-only workspace transformation, windowing, block pruning, compression, Phase II, access to G0-T2 or the original gate4, canonical change, or automatic promotion.

## 8. Reset sensitivity diagnostic

Still omitted (S1c section 7). If the owner wants it, it needs its own build with a verified initialization invariant, kept separate from every principal build and timing comparison, and reported as a sensitivity result.

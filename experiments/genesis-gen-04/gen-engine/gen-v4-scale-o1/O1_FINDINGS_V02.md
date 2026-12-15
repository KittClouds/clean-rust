# GENESIS O1 findings (V02, qualified)

**Status:** scientific results for dual-scientist review. Proposed, not promoted. No canonical integration. No subsequent optimization. The v1 measurements are preserved as unqualified historical evidence (see `O1_HISTORICAL_V1_STATUS.md`) and are not reused for decisions here, except where stated.

## 1. What was measured and how it is qualified

Every V02 result comes from binaries whose receipts carry the build identity: feature switches, executable path and SHA-256, manifest and lockfile hashes, and the build-time source-tree identity (`3b8121c9…c4`, 31 files). Retrieval sources are unchanged since the manifest (`direct_runtime.rs` and `pipeline.rs` hashes match), so the identity repair did not alter retrieval behaviour.

## 2. Correctness (qualified)

| Check | Result |
|---|---|
| Fixture v2, final receipts, six configurations | 378 digest and count fields equal to the earlier v02 run, 0 mismatches |
| Lifecycle with observation (V3-AB over GEN-ACQ v01 compound config), four configurations | Every retrieval digest and every observation digest equal the historical reference |
| Authoritative parity, reference vs compact, timing matrix | 210,000 fields, 0 mismatches over 30 paired process blocks (five SCALE populations, six blocks, continuous admission) |
| Golden verification (`gen-golden verify`), reference and compact | 7,120 checked, 0 mismatches each |

## 3. Fallback lifecycle: compact → historical fallback → observation → compact

Sequence run in the lifecycle binary: `compact_plain` → `fallback_compound` (additive groups, historical storage) → `observe_only_after_fallback` → `compact_after_fallback` → empty query → `fallback_again` → `mixed_width` (fallback) → refused oversize query → `compact_final`.

- Observation is the `v3_inventory_into` path. It returns an inventory of the same length as the candidate count on every successful query (4, 5, 3, 4, 7, 3). It is called after each successful retrieval and once more on the fallback workspace with no new query.
- Storage mode: compact build (counters): compact on three retrieval queries, fallback on three retrieval queries (`fallback_compound`, `fallback_again`, `mixed_width`), historical allocation on two events, reclaim on two compact queries following fallback. `observe_only_after_fallback` is observation without retrieval and is not counted as a query.
- Refused queries (empty and oversize) do not change winner state or live bytes.

## 4. Resource accounting (exact bytes)

| Quantity | Measured | Predicted | Match |
|---|---:|---:|---|
| Live increase from one fallback on the compact build (8 documents) | 3,072 B | 8 × 32 × 12 = 3,072 B | exact |
| Compact build live after compact query that reclaims the fallback arrays | back to baseline (82,344 B) | baseline | exact |
| Baseline difference, reference minus compact (resident winner state) | 2,816 B | 3,072 − 256 = 2,816 B | exact |
| Observation gross requested bytes over the lifecycle | 372 B total (36–84 B per observation) | n/a | recorded |
| Per-query retrieval and observation allocation, SCALE populations | identical reference vs compact, 5 of 5 populations | identical | exact |

Projected resident saving at scale is 11 bytes per winner slot: 3,520,000 B (3.36 MiB) at 10,000 documents and 35,200,000 B (33.57 MiB) at 100,000. These are layout projections; the fixture confirms the layout exactly at 8 documents.

Reading: "live" is net requested bytes (allocations minus deallocations) reported by the counting allocator in each binary. "Gross" is every allocation request during the measured span. Compact storage does not add per-query churn, and it removes about 11 bytes per slot of resident state.

## 5. Timing (qualified; six blocks, alternating order, five timed sweeps)

Design: blocks 0, 2, 4 are reference-first and blocks 1, 3, 5 are compact-first. Statistic: mean over five arms of per-arm acquisition p50. Reduction: (reference − compact) / reference, positive = faster. The classifier is the one stated in `O1_TIMING_RESULTS_V02.json`; the O1 lock text is not on disk.

| Population | Median reduction | Blocks + / − | Reference spread | Compact spread | Disposition |
|---|---:|---:|---:|---:|---|
| 10K moderate | −0.29% | 3 / 3 | 9.1% | 11.5% | NO_RESOLVABLE_REGRESSION |
| 10K ubiquitous | +13.10% | 5 / 1 | 17.9% | 36.7% | MEASUREMENT_INCONCLUSIVE |
| 10K mixed | +11.52% | 6 / 0 | 11.9% | 15.8% | NO_RESOLVABLE_IMPROVEMENT |
| 10K rare | −11.08% | 2 / 4 | 37.4% | 43.6% | MEASUREMENT_INCONCLUSIVE |
| 100K mixed | +18.32% | 6 / 0 | 65.5% | 31.0% | NO_RESOLVABLE_IMPROVEMENT |

Interpretation:

- No population resolves under the classifier. The 10K mixed and 100K mixed medians are positive in all six blocks, but each is smaller than the larger contemporaneous spread.
- The V02 spreads are lower than V01 for 10K moderate and 10K mixed, and higher for 100K. The matrix is noisy; the cause is unmeasured (background load was not controlled or recorded).
- Direction on mixed populations is consistently favourable to compact storage in both matrices (V01: +6.3% and +26.9% at 100K; V02: +11.5% and +18.3%). This is a direction, not a resolved effect.
- The classifier is a reconstruction. The thresholds (3.6%) follow the reused DFG rule. The mapping from spread to disposition is stated in the results file for audit.

## 6. Defect controls (historical, unqualified)

- **C1 (ordinal offset):** detected in 14 of 14 population runs (v1, unqualified).
- **C2 (kind-only quality decode):** detected in 0 of 14 runs (v1, unqualified). No population and no fixture forces a same-kind quality conflict, so the instrument has not been shown to fire. Open gap, carried forward.

## 7. Verification boundaries that carry forward

- Shadow and defect-control population runs are v1 and were not repeated (retrieval unchanged).
- Feature-suite results (67/67 in four configurations) are v1 and were not repeated.
- Tiered admission was not included in the V02 timing matrix.
- Rule-level encode/decode and boundary fixtures were not built.
- Fallback is not exercised on any SCALE population (no additive groups there); its engine-level evidence is the lifecycle.
- Payload bytes, attachment decisions and adaptive delivery profiles are not separately digested (inherited gap).

## 8. Discrepancies and disposition

1. The O1 lock text is not on disk. The consolidated appendix was used as the controlling text.
2. The v2 fixture on disk predated the lifecycle addition; all binaries were rebuilt from the final source tree before the final receipts, and the v02 digests were reproduced exactly.
3. The shared V02 Worker token does not provide per-agent writer attribution. This is a documented infrastructure limitation and is recorded in the receipt, not treated as a blocker.
4. The Library receipt is client-hashed; the server allowlist does not cover the output folder.

## 9. Disposition for dual-scientist review

Qualified correctness: pass on every check run under the repaired identity. Resource: per-query neutral; resident saving exact on the fixture, projected at scale; fallback reclaim exact. Timing: no resolved change in either matrix; mixed-population direction consistently favourable, not resolved. Open: C2 trigger; quiet-machine timing repeat. Recommend the scientists decide whether O1 is accepted as a correctness-and-memory result, with C2 and timing recorded as open.

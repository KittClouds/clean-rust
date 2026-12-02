# GEN-V4-SCALE-S1c: eligibility and traversal decomposition (findings)

**Status:** measurement complete for the declared scope. Stop for dual-scientist review. Nothing was implemented as authoritative retrieval, promoted, or executed beyond the declared measurements.
**Parent:** `research:run:genesis-v4-scale-s1:ordinal-metrology:20261201T180101Z`.
**Classification:** measurement-only developmental flight, Phase I.
**Canonical `gen-engine/src/`:** no file under `src`, `tests`, `examples` or the Cargo manifests was modified after the S1 receipt (mtime check, 0 files). The local aggregate hash of this tree is recorded in `V4_SCALE_S1C_SOURCE_MANIFEST_V01.json`; it does not reproduce the S1 manifest's aggregate label, so the mtime evidence is the basis for the claim.

## 1. Dispositions (qualification and exploration kept separate)

| Track | Qualification | Exploration | Terminal dispositions |
|---|---|---|---|
| Eligibility decomposition (C1) | PARTIAL: entry, scan (including min-df and candidate construction combined), pre-scoring sort, inventory and pre-rank, and cap truncation separately timed; min-df not separately timed | Mechanism characterized | ELIGIBILITY_COMBINED_STAGE_MEASURED; PRE_SCORING_SORT_MEASURED; MINDF_WORK_COUNTED_NOT_TIMED |
| Traversal decomposition (C2) | PARTIAL: group-class intervals timed; posting reads, first-touch resets and winner arithmetic not separated by timing | Mechanism characterized by exact counts | TRAVERSAL_COUNTS_EXACT; GROUP_CLASS_TIME_MEASURED; SUBSTAGE_TIMING_NOT_SEPARATED |
| Replicate variability | Three process repeats per build and regime | Descriptive | VARIABILITY_CHARACTERIZED |
| Instrumentation overhead | Not resolved at the replicate level on this host | Descriptive | OVERHEAD_NOT_RESOLVED |
| Retrieval equivalence | PASS across all builds, controls and the 100K preflight | n/a | RETRIEVAL_PARITY_ESTABLISHED |
| Reset sensitivity diagnostic | NOT EXECUTED (see section 7) | n/a | BLOCKED_AND_OMITTED |

Qualification and exploration are reported independently. A passing parity check qualifies no optimization. A characterized cost share qualifies no optimization.

## 2. Build configurations

Three independently identifiable builds from one isolated tree (`gen-engine-scale-s1c`), each in its own target directory:

- **C0 clean**: no feature flags. The S1b hot path with one change described in section 2.1.
- **C1 stage-timed** (`s1c_timers`, which implies `s1_timers`): S1b stage marks plus four sub-boundaries inside `v3_build_pool` (entry, after the eligibility scan, after the pre-scoring sort, after inventory recording, after cap and depth truncation), and one clock pair per query group recorded by class. No clock inside the posting loop and none around any individual minimum-df call.
- **C2 work counters** (`s1c_counters`, which implies `s1_counters`): exact counts for the eligibility and traversal decomposition. No clock reads are added by this build.

No ordinal shadow runs in any timing build. The historical `StageTelemetry` ABI, cap-32 query semantics and original retrieval mathematics are unchanged.

### 2.1 One refactor in the C0 path (disclosed)

The tier decision in `v3_build_pool` was split into explicit steps so the work counters can be taken without a second minimum-df call. The logic is equivalent, including NaN behaviour (negated comparisons). Equivalence is verified by retrieval digests across all builds and populations (section 5), and the historical golden and gate tests pass. The directive's "original retrieval mathematics" is preserved; the control flow of this one function is not byte-identical to S1b.

### 2.2 Tier naming

The engine's code tier 0 (coverage at or above the floor) is reported as **tier-1 candidates**, and the code's tier 1 (backfill eligible) as **tier-2 eligible**, matching the directive's wording. These are the same counts S1b called tier 1 and tier 2.

## 3. Eligibility decomposition (`V4_SCALE_S1C_ELIGIBILITY_DECOMPOSITION_V01.json`)

Shares of acquisition time, A2 exhaustive arm. Each value is the mean over three process repeats of the per-repeat p50 of paired shares.

| Part | moderate | mixed | ubiquitous | rare | 100K mixed |
|---|---|---|---|---|---|
| Entry gap | 0.0% | 0.0% | 0.0% | 0.1% | 0.0% |
| Scan incl. min-df and candidate construction (combined) | 16.4% | 23.7% | 10.8% | 3.0% | 24.3% |
| Pre-scoring `sort_unstable_by` | 16.4% | 4.5% | 17.6% | 3.3% | 3.4% |
| Inventory and pre-rank | 1.1% | 0.3% | 0.9% | 0.4% | 0.5% |
| Cap and depth truncation | 0.0% | 0.0% | 0.0% | 0.1% | 0.0% |
| Post-pool intent and rev-max | 0.3% | 0.2% | 0.1% | 0.9% | 0.0% |

Eligibility as a whole (sum of parts) is 28% to 36% on moderate, mixed, ubiquitous and 100K. This is consistent with S1b's 28% to 36%.

Exact work counts, mean per query (C2):

| Count | moderate | mixed | ubiquitous | rare | 100K mixed |
|---|---|---|---|---|---|
| Touched documents examined | 2,612.9 | 8,429.4 | 9,997.9 | 108.0 | 85,264 |
| Below-floor (not tier-1) | 2,384.3 | 8,210.0 | 3,427.3 | 100.6 | n/a |
| Zero-coverage rejects | 0 | 0 | 0 | 0 | n/a |
| Min-df calls | 2,384.3 | 8,210.0 | 3,427.3 | 100.6 | 82,969 |
| Winner slots examined by min-df | 19,074.6 | 65,679.8 | 27,418.7 | 804.9 | n/a |
| Non-None winner slots examined by min-df | 2,614.5 | 16,557.5 | 14,978.7 | 100.6 | n/a |
| Tier-1 candidates | 228.6 | 219.4 | 6,570.6 | 7.4 | n/a |
| Tier-2 eligible | 1,639.9 | 991.2 | 22.4 | 100.6 | n/a |
| Tier-2 rejected by min-df | 0.0 | 6,608.7 | 3,404.9 | 0.0 | n/a |
| Tier-2 rejected by visible coverage | 744.4 | 610.0 | 0.0 | 0.0 | n/a |
| Eligible before cap | 1,868.5 | 1,210.6 | 6,593.0 | 108.0 | 11,683 |
| Acquired after cap | 150.0 | 143.7 | 150.0 | 108.0 | n/a |
| Inventory records (logical bytes = 6 per record) | 1,868.5 (11,211 B) | 1,210.6 (7,264 B) | 6,593.0 (39,558 B) | 108.0 (648 B) | n/a |

Two readings matter for the next step.

- **Min-df dominates the rejection work on mixed.** Of 8,210 below-floor candidates, 6,609 are rejected at the min-df test, and each min-df call examines all eight winner slots. Min-df work is large in count but is not separable in time (section 6).
- **The pre-scoring sort is a real and separately timed share on moderate and ubiquitous.** On ubiquitous it is larger than the scan share. It sorts 6,593 eligible candidates to keep 150.

## 4. Traversal decomposition (`V4_SCALE_S1C_TRAVERSAL_DECOMPOSITION_V01.json`)

Group-class share of acquisition, C1, A2 arm:

| Class | moderate | mixed | ubiquitous | rare | 100K mixed |
|---|---|---|---|---|---|
| Singleton non-additive | 25.1% | 44.7% | 48.7% | 6.8% | 67.7% |
| Multi-expansion non-additive | 0.0% | 0.0% | 0.0% | 5.5% | 0.0% |
| Empty | 0.0% | 0.0% | 0.0% | 0.0% | 0.0% |
| Additive present | 0.0% | 0.0% | 0.0% | 0.0% | 0.0% |
| Loop residual, unassigned | 0.2% | 0.1% | 0.1% | 0.5% | 0.0% |

Exact counts, mean per query (C2):

| Count | moderate | mixed | ubiquitous | rare |
|---|---|---|---|---|
| Active group width | 8.0 | 8.0 | 8.0 | 8.0 |
| Groups by class (singleton / multi) | 8.0 / 0 | 7.5 / 0.5 | 8.0 / 0 | 4.8 / 3.3 |
| Posting visits (singleton / multi) | 3,138.8 / 0 | 17,412.8 / 3.3 | 53,724.3 / 0 | 73.0 / 97.1 |
| First-touch events (singleton / multi) | 2,612.9 / 0 | 8,428.8 / 0.6 | 9,997.9 / 0 | 64.4 / 43.6 |
| Initial winner assignments (singleton / multi) | 3,138.8 / 0 | 17,412.8 / 1.6 | 53,724.3 / 0 | 73.0 / 48.6 |
| Winner replacements | 0 | 0.02 | 0 | 0.01 |
| Rejected competitors | 0 | 1.6 | 0 | 48.6 |
| Logical winner reset bytes | 334,449 | 1,078,958 | 1,279,735 | 13,824 |
| Logical other document reset bytes | 83,612 | 269,740 | 319,934 | 3,456 |

Counter identity checks passed on every query in every regime (section 5): postings by class sum to the S1 posting count, first-touch events equal the touched-document count, and initial assignments, replacements and rejected competitors plus literal-first skips equal postings minus additive accumulations.

Three structural facts follow from the counts, and none depends on timing:

1. **Singleton groups never compete.** Every posting in a singleton group is an initial assignment, with zero replacements and zero rejections. The comparison that the singleton-specialization candidate would remove is therefore never taken as a rejection.
2. **Most winner-state resets are never written.** Each first touch resets all active group slots, but only a fraction receive an assignment: 15% on moderate, 26% on mixed, 67% on ubiquitous and 14% on rare. The reset is a logical byte count from the layout, not a traffic measurement.
3. **Active width is already a reset bound.** Reset fills use `group_count`, so the active-width candidate (W1) has no reset saving left to win. On R23 the mean active width is 18.5.

The rare regime is the only one with multi-expansion groups (3.3 per query), which account for 5.5% of its acquisition. Empty groups occur only on R23 (mean 1.5 per query), and additive groups occur in no population.

## 5. Verification (`V4_SCALE_S1C_VERIFICATION_V01.json`)

- **Retrieval equivalence across builds.** Candidate identities and score bits, candidate ordering, menu identities and ordering, packed identities and delivery order: zero mismatched rows across C0, C1 and C2 on every population (R23 titled 60 queries, S01 40, LONGPROSE developmental 36, SCALE 10K moderate, mixed, ubiquitous and rare at 200 queries each, 100K mixed preflight 200 queries). Every build's digests equal the S1b C0 digests on the same corpus and seed.
- **Historical refusal.** R23 Q43 (`QueryTooLarge`) is preserved in every arm and build. Its counters are zero and its engine diagnostic is not refreshed, so it is excluded from identity sums, as in S1b. Before this exclusion was added, the identity check reported exactly this one query, and nothing else.
- **Identity checks.** All exact identities pass on every checked query: 200 per SCALE regime, 59 on R23 (one refused and excluded), 40 on S01, 36 on LONGPROSE, for all five arms.
- **Determinism.** C2 counters are identical across the three process repeats for every regime and arm.
- **Partition identity.** The eligibility sub-parts sum exactly to the S1b eligibility stage on every sample; zero mismatched samples. The traversal loop residual is never negative.
- **Historical golden.** `gen-golden verify`: `{"checked":7120,"mismatches":0}`. This is the golden check count. The historical 7,200 assertion count was **not recounted** in this flight; the golden result is reported as produced, not as a recount.
- **Test suite (`cargo test --release`, S1c tree):** lib unit 31 passed; acquisition gates 11 passed; entropy gates 5 passed; historical parity 1 passed; V3 math gates 6 passed; V401b controls 7 passed. All passed, with zero failures.
- **Control datasets.** R23 titled, S01 and LONGPROSE (developmental only) pass parity and identity checks. `V4_SCALE_S1C_VERIFICATION_V01.json` section `controls`.

## 6. Replicate variability and instrumentation overhead

Repeat-level A2 acquisition p50 (µs), three process repeats, rotated build and arm order:

| Regime | C0 per repeat | C0 CV | C0 range (% of median) |
|---|---|---|---|
| moderate | 356, 344, 320 | 5.4% | 10.5% |
| mixed | 758, 786, 783 | 2.0% | 3.6% |
| ubiquitous | 1,515, 1,527, 1,606 | 3.2% | 6.0% |
| rare | 99, 81, 84 | 11.0% | 21.6% |

Instrumentation overhead, paired by repeat (build p50 / C0 p50 − 1), A2 arm:

| Regime | C1 per repeat | C1 median | C2 per repeat | C2 median |
|---|---|---|---|---|
| moderate | −2.7%, +17.3%, +17.1% | +17.1% | +13.0%, +2.5%, +3.1% | +3.1% |
| mixed | +4.7%, −3.3%, +1.4% | +1.4% | +22.8%, +11.9%, +9.7% | +11.9% |
| ubiquitous | +3.3%, +3.6%, −4.2% | +3.3% | +11.0%, +9.0%, +16.3% | +11.0% |
| rare | −6.7%, −13.1%, −9.6% | −9.6% | −19.1%, +5.1%, +20.5% | +5.1% |

At 100K mixed (preflight, see section 8) the spread is wider still, with C1 and C2 per-repeat overheads from +14% to +67%, all positive in this single preflight and not a baseline.

**Overhead is not resolved.** Signs change across repeats, and the spread exceeds the claimed effect in every regime. The clock reads at the sub-boundaries and group classes are real additions inside the timed path, but this host does not separate them from its run-to-run variation. No timing claim in this flight depends on the overhead being small. The shares are reported as shares of the same run's acquisition time, which reduces, but does not remove, this variation.

We do not attribute the variation to thermal or power effects. No thermal observation was made.

## 7. Reset sensitivity diagnostic: not executed

The optional pre-zeroed or skipped-fill control was not built. The directive allows it only if the original initialization invariant can be verified and kept isolated from principal builds. The epoch-stamp invariant is verifiable, but a pre-zeroed variant changes cache residency and memory-access ordering, and the directive asks that any reset cost be reported as a sensitivity result rather than subtracted. That report needs its own build and its own verification. It is **omitted** and recorded as blocked, not claimed.

## 8. 100K mixed preflight

Three process repeats per build, one repeat of five sweeps each (`V4_SCALE_S1C_100K_PREFLIGHT_SUMMARY_V01.json`). Digests are equal across all nine processes. This is a resource and feasibility preflight, not an overhead baseline. Shares at 100K (A2): scan 24.3%, pre-scoring sort 3.4%, singleton traversal 67.7%. The mean touched documents per query are 85,264 and min-df calls 82,969, which makes the scan share a dense cost at this scale.

## 9. Scientific reading

1. **The pre-scoring sort is the only eligibility sub-stage that is timed directly and is large.** It is 16% to 18% on moderate and ubiquitous. The scan share is larger on mixed and 100K, but it combines three things that cannot be separated without per-call instrumentation.
2. **Min-df work is large in count and not separable in time.** Min-df calls rise with scale (2.4k to 83k per query), and on mixed most rejections are min-df rejections.
3. **Traversal on singleton groups is writes and reads, not competition.** No singleton competitor is ever rejected. The cost is posting reads plus first-touch and winner writes, and S1c cannot divide that interval further.
4. **Most reset writes are never used.** The winner-state reset writes all active slots for each touched document, but only 14% to 67% of those slots receive an assignment. This is a layout fact, and any time effect is unmeasured.
5. **The overhead question is not settled by this host.** The replicate spread is larger than the instrumentation effect, so instrumented shares should be read as attributions, not as time saved by any change.

## 10. Limits

- The scan (including min-df and candidate construction) is not separated in time. Min-df is counted, not timed.
- Posting reads, first-touch resets and winner arithmetic are not separated in time. Group-class intervals include all three.
- Instrumentation overhead is not resolved on this host (section 6).
- Hardware counters are NOT_MEASURED. No authorized unprivileged interface was verified, and none was attempted.
- Allocation calls and bytes were not measured. Logical bytes are layout-derived.
- Additive groups occur in no population. Additive behaviour is not exercised by any measurement here.
- The 100K mixed preflight used one repeat of five sweeps per process.
- The 1M regime is analytical only.
- LONGPROSE is developmental only.
- The historical 7,200 assertion count was not recounted.
- The S1 aggregate source hash could not be reproduced with a documented method. The canonical tree claim rests on the mtime check.

## 11. Artifacts

- Eligibility: `V4_SCALE_S1C_ELIGIBILITY_DECOMPOSITION_V01.json`
- Traversal: `V4_SCALE_S1C_TRAVERSAL_DECOMPOSITION_V01.json`
- Variability: `V4_SCALE_S1C_REPLICATE_VARIABILITY_V01.json`
- Overhead: `V4_SCALE_S1C_INSTRUMENTATION_OVERHEAD_V01.json`
- Verification: `V4_SCALE_S1C_VERIFICATION_V01.json`
- Opportunity matrix: `V4_SCALE_S1C_OPPORTUNITY_MATRIX_V01.json`
- Next flight: `V4_SCALE_S1C_NEXT_FLIGHT_PROPOSAL_V01.md`
- 100K preflight: `V4_SCALE_S1C_100K_PREFLIGHT_SUMMARY_V01.json`
- Source and artifact identities: `V4_SCALE_S1C_SOURCE_MANIFEST_V01.json`
- Receipt: `V4_SCALE_S1C_RECEIPT_V01.json`
- Raw: `raw/` (controls, 10K matrix in `scale10k_*_rep*.json`, 100K in `scale100k_*`)
- Diagnostics: `diagnostics/S1C_INSTRUMENTATION_PATCH_V01.diff` and `diagnostics/s1c_timing.rs`
- Scripts: `scripts/run_s1c_matrix.sh`, `scripts/run_s1c_100k.sh`, `scripts/s1c_build_artifacts.py`, `scripts/s1c_100k_summary.py`, `scripts/s1c_controls.py`, `scripts/s1c_source_manifest.py`

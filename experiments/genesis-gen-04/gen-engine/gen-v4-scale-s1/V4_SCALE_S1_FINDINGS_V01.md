# GEN-V4-SCALE-S1: combined findings (S1a and S1b)

**Status:** S1 complete for its declared scope. Stop for Scientist 1 and Scientist 2 review. Nothing was implemented as authoritative retrieval, promoted, or executed beyond the declared measurements.
**Parent:** `research:run:genesis-v4-scale-s0:state-anatomy:20261201T161351Z`.
**Canonical `gen-engine/src/`:** unchanged (aggregate `d206894787…`, 25 files).

## 1. Track dispositions

| Track | Qualification | Exploration | Terminal dispositions |
|---|---|---|---|
| S1a ordinal reconstruction shadow | Shadow-equivalence contract PASS on declared populations; authoritative O1 NOT TESTED | Mechanism characterized | ORDINAL_SHADOW_EQUIVALENCE_ESTABLISHED; ORDINAL_FALLBACK_VERIFIED (genuine additive configurations); ORDINAL_FALLBACK_UNRESOLVED (not exercised on historical populations); DESCRIPTOR_LIFETIME_VERIFIED; COMPACT_ALLOCATION_CHARACTERIZED; OBSERVATION_ISOLATION_VERIFIED |
| S1b sub-stage metrology | PARTIAL (acquisition attribution; traversal and eligibility internals not separated) | Mechanism characterized (acquisition attribution); Preliminary (traversal internals) | TITLED_R23_BASELINE_ESTABLISHED; STAGE_METROLOGY_PARTIAL; INSTRUMENTATION_OVERHEAD_CHARACTERIZED; HARDWARE_ATTRIBUTION_UNRESOLVED; RESOURCE_LIMIT_IDENTIFIED; DEVELOPMENT_OPPORTUNITY_CHARACTERIZED |

Qualification and exploration are reported independently. A passing shadow qualifies nothing authoritative. A characterized cost attribution qualifies no optimization.

## 2. S1a: ordinal shadow (summary)

- 696,761,811 slot comparisons across 21 dataset-arm pairs (R23 titled, S01, LONGPROSE, SCALE 10K rare, moderate, mixed, ubiquitous). **Zero mismatches. Zero authoritative output differences.**
- Sensitivity control: a faulty shadow is detected (253,204 mismatches); authoritative outputs unchanged.
- Rule-level controls: 15 cases pass against an independent restatement of the historical rule. Engine-level controls: additive fail-closed fires on genuine compound-identifier configurations; literal-first rejection observed; alternating supported and fallback lifecycle clean.
- Allocation-only at 100K: historical scratch 54,721,256 B; compact ordinal payload 16,000,000 B; projected compact scratch 19,521,256 B. The combined authoritative-plus-shadow footprint (70,721,256 B) is not an achieved compact footprint.
- **Correction (append-only):** the 10K compact-scratch formula field in the allocation artifact read 19,521,256 B. The correct value is **1,971,256 B** (5,491,256 − 5,120,000 + 1,600,000). The 100K projection is unchanged. The original artifact is not overwritten; see `V4_SCALE_S1A_CORRECTION_LEDGER_V01.json`.
- Additive and mixed groups do not occur in any historical population. Fallback is verified only on the engine-level and rule-level controls.

## 3. S1b: sub-stage metrology (summary)

- **Input identity:** titled R23 loaded identically to the correctness verifier; passage digest equal in Python and in the harness. Historical title-stripped timing unchanged and not merged.
- **Titled R23 baseline** (C0, two replicates): acquisition p50 about 57 µs (A0), 73 µs (A1), 99 µs (A2), 74 µs (A3), 97 µs (A4); end-to-end p50 68 to 155 µs; candidate counts equal the correctness verifier.
- **Stage attribution** (exhaustive arm, paired share of acquisition): structural scoring 58% on R23, 36% on S01, 80% on LONGPROSE, 56% on the rare regime, 29% on moderate, 21% on mixed, 19% on ubiquitous, 3% on 100K mixed. Posting traversal and accumulation 27 to 68% on the dense regimes and 100K. Eligibility and candidate construction 28 to 36% on moderate, mixed, ubiquitous and 100K. Post-scoring sort at most 1.4%.
- **Physical coordinates** (C2, refused Q43 excluded): R23 P 40,799, H 36,172, W 36,351, S 3,268 (A2); mixed P 3,483,216, H 3,482,888, A 28,746; 100K mixed P 37,232,735, A 30,000. Consistent with S0.
- **Parity:** retrieval digests (candidate identities and score bits, packed ids, menu length) equal across C0, C1 and C2 on every population: 0 mismatched rows of 5,580 comparisons.
- **Overhead:** C1 stage marks are not separable from run-to-run variation (−9% to +2% on the exhaustive acquisition median, mixed signs). C2 counters show a small positive shift on the dense SCALE regimes (+4.5% to +7% on A2) and no clear shift elsewhere.
- **Resource preflight:** 100K mixed ran under a reduced protocol (1 repeat, 5 sweeps). It is a single measurement, not an overhead baseline.

## 4. Scientific reading

1. **The reconstruction is exact where it was tested.** Compact state reproduces every decoded field on the declared populations, and fails closed on additive configurations. It does not establish any speed or cache effect.
2. **The cost is in structural scoring on the sparse and small-set populations, and in traversal and eligibility on the dense ones.** The two regimes call for different mechanisms, and no single optimization addresses both.
3. **Traversal and eligibility are not yet decomposed.** Their internal splits decide between singleton specialization, the min-df fold and winner-state work. Choosing among them now would be a prediction.
4. **Posting-stage dominance is a computational cost attribution.** It does not establish memory-bandwidth saturation or cache residency, and S1 does not claim either.
5. **Memory and time are different questions.** The index is 82% of total retained allocation at 100K, and the workspace is 18%. Winner-state compaction reduces the workspace, not the index, and does not by itself reduce time.

## 5. Limits

- Additive and mixed groups do not occur in historical populations. Exceptional values are covered only at rule level.
- Traversal internals, the pre-scoring candidate sort and min-df evaluation are not separated.
- Hardware counters: NOT_MEASURED. No authorized unprivileged interface was verified.
- Allocation calls and bytes were not measured in the S1b harness.
- Competitive-arm structural attempts and exclusions were not exported.
- The 100K mixed run used a reduced protocol.
- LONGPROSE is developmental only.
- The historical 7,200 assertion count was not recounted.

## 6. Decision output

See `V4_SCALE_S1_NEXT_FLIGHT_PROPOSAL_V01.md` and `V4_SCALE_S1_OPPORTUNITY_MATRIX_V02.json`. The evidence-ranked recommendation is a measurement-only traversal and eligibility decomposition, followed by singleton specialization as a single isolated change if the decomposition supports it. O1 is ranked after the decomposition because its structural-path decode cost is unmeasured, and no candidate is combined with another without independent controls.

## 7. Artifacts

- S1a: `V4_SCALE_S1A_FINDINGS_V01.md`, `V4_SCALE_S1A_ORDINAL_CONTRACT_V01.json`, `V4_SCALE_S1A_SHADOW_PARITY_V01.json`, `V4_SCALE_S1A_TRANSITION_CONTROLS_V01.json`, `V4_SCALE_S1A_FALLBACK_VERIFICATION_V01.json`, `V4_SCALE_S1A_ALLOCATION_RESULTS_V01.json`, `V4_SCALE_S1A_CORRECTION_LEDGER_V01.json`, `V4_SCALE_S1A_RECEIPT_V01.json`.
- S1b: `V4_SCALE_S1B_FINDINGS_V01.md` and the S1b artifact set listed in it, with `V4_SCALE_S1B_RECEIPT_V01.json`.
- Combined: `V4_SCALE_S1_SOURCE_MANIFEST_V01.json`, `V4_SCALE_S1_VERIFICATION_V01.json`, `V4_SCALE_S1_OBSERVATION_CONTRACT_V02.md`, `V4_SCALE_S1_OPPORTUNITY_MATRIX_V02.json`, `V4_SCALE_S1_NEXT_FLIGHT_PROPOSAL_V01.md`, `V4_SCALE_S1_RECEIPT_V01.json`.
- Raw: `raw/` (S1a) and `raw/final/` (S1b). Diagnostics: `diagnostics/`. Scripts: `scripts/`.

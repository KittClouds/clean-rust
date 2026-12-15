# GENESIS V4-02G — Admission geometry, Step 0 (findings, V01)

**Scope:** read-only source verification and mathematical opportunity audit. No implementation, no retrieval executed, no threshold or exponent fitted, no canonical change, no neural computation, no G0-T2 access, no unopened evaluation access. All numbers come from recorded artifacts or from arithmetic on them (DERIVED); tokenization of queries and corpus text is RECONSTRUCTED; the offline ordering and counterfactual results are OFFLINE_DIAGNOSTIC and do not influence any runtime selection.

**Labels:** MEASURED (recorded value), DERIVED (arithmetic on recorded values), RECONSTRUCTED (engine tokenization rule applied to text), OFFLINE_DIAGNOSTIC, BLOCKED_BY_TELEMETRY (not exported).

## 0. Disposition

| Terminal disposition | Result | Basis |
|---|---|---|
| `EXISTING_CAPABILITY_IDENTIFIED` | **Yes** | V3-A continuous smoothing and GEN-ACQ v02 visible weighting already recover most of the geometry-limited losses |
| `NO_INCREMENTAL_GEOMETRY_OPPORTUNITY` | **Yes** | Strong-witness headroom above the best existing arm is 4 at K=10 and 2 at K=24. The admission-threshold counterfactuals trade hundreds of grade-0 admissions for one or two strong witnesses |
| `BLOCKED_BY_TELEMETRY` | **Yes** | Per-group weights, frozen per-query OOV counts, positional coherence components and V3 structural scores are not exported |
| `DENOMINATOR_OPPORTUNITY_IDENTIFIED` | No | Denominator-only relaxation crosses the floor for 2 strong and 1,100 grade-0 floor-missed rows (upper bound, reconstructed OOV) |
| `WEIGHTING_OPPORTUNITY_IDENTIFIED` | No | Visible weighting versus uniform is a swap: 3 strong lost, 3 strong gained (net 0) |
| `ELIGIBILITY_OPPORTUNITY_IDENTIFIED` | No (small) | 3 strong lost to the df and quality gates; those gates remove 7,043 candidates of which 3 are strong |
| `INSPECTION_PRIORITY_OPPORTUNITY_IDENTIFIED` | No (ceiling only) | Oracle ceiling 98 strong at K=10; V3-A captures 94; no tested coverage-aware key beats the continuous ordering |

**Recommendation.** No primary mechanism is justified for implementation authorization. The one candidate examined that was not previously tested (denominator-only exclusion of absent groups) fails on pool precision. The measurement gaps listed in §8 must be closed before any geometry claim can be sharpened. See `V4_02G_EXPERIMENT_PROPOSAL_V01.md`.

## 1. Source verification

Every equation is bound to a function and line range in `V4_02G_SOURCE_EQUATION_MANIFEST_V01.json` (E01–E26). The relevant results:

- **Current source does not match the registered arm locks.** `direct_runtime.rs` hashes to `51138eb…`; the GEN-ACQ v02 lock records `98585d67…` and the V3-math lock `e18bb73…`. Behaviour is verified equal to the registered outputs: R23 GEN 60 of 60 and GEN-ACQ v02 60 of 60 queries identical, and the golden verifier passes 7,120 digests with 0 mismatches. The differences are therefore not behavioural on the verified paths, but the locks should not be cited as the current source.
- **Coverage numerator and denominator.** Frozen Gen: `C = min(1, Σ_g q_g / gc)` with `gc` counting **all** query groups, including groups with no corpus postings (idf_blend = 0). GEN-ACQ v02: `C = min(1, Σ_g q_g · r_g)` with `r_g` the visible rarity weights normalized over visible groups only (`VisibleOnly`, OOV weight 0).
- **Quadratic factor.** `L · C²` is applied as the pool key in the frozen and ACQ tier-1 path (direct_runtime 1826–1830), in the tier-2 backfill key (1396–1401), and in the V3 tiered arm (2593–2599). It is not the final score; the final score is `key · (1 + best_coh)` (2128).
- **Continuous smoothing.** `s(C) = γ + (1−γ)C²` with γ = 0.25 (v3_math 276–279) is applied only in the V3 continuous admission arms (V3-A, V3-AB; 2620–2640).
- **Coherence uses a second coverage representation.** The coherence fraction `f_cov` (1972) is an unweighted count of matched groups with positions, distinct from weighted `C`.
- **Historical description versus implementation.** The historical form `C_vis = Σ w_g m_g / Σ_{g∈V_q} w_g` is correct only for GEN-ACQ v02. Frozen Gen uses a uniform denominator over all groups, so the historical description does not hold for the incumbent. The tiered form `S_pre = L C²` is a within-tier key only; tier is the primary sort key.

## 2. Historical duplication audit

`V4_02G_HISTORICAL_OPERATOR_MATRIX_V01.json` lists 20 operators (H01–H20). The five named artifact identifiers (`art_388140f20bd48176`, `art_29c799a25a1045f9`, `art_8fc69ef34ce3811e`, `art_d2cc36f83ca982c0`, `art_c71c331d3f511c80`) **do not resolve** in the Library and do not occur in any local file. The matrix is built from the flight reports by filename. The mapping of identifiers to reports is **not verified**.

Mechanisms already tested or rejected, which this step does not re-propose under a new name:

- Coverage floor removal (H11) and floor 0 with exponent 0 (H12): rejected.
- Visible-only and capped OOV policies (H01): VisibleOnly adopted.
- Tier-2 backfill with slot cap and visible quality floor (H03): adopted, and the slot-cap budget is already rejected as a lever (H17).
- Continuous smoothing (H05): adopted in V3-A; this is the decoupling that §5 finds is already realized.
- Structural depth 24 (H06), ratio cut (H08), threshold ABC (H09), entropy (H10), locality ordering (H16): tested and rejected or unchanged.

Not previously tested: **denominator-only exclusion of absent groups with uniform visible weights (H19)**. It is the one novel arm examined here, and §5 rejects it on pool precision. The IDF blend (H18) exists in source with default 0 and no registered historical result was located; it is UNVERIFIED and was not tested here.

## 3. Residual boundary ledger: K_A versus K_R

**K_A (acquisition capacity, 150) does not bind.** The largest eligible inventory is 104 candidates per query on R23 (3,268 eligible in total, 59 queries). The historical report's 1,161 eligible S01 candidates were all admitted. Capacity is not a residual source.

**The V3 `ELIGIBLE_NOT_ADMITTED` label is a structural-depth exclusion, not an admission failure.** The 00B analysis defines it as `in_inventory is True and tier is None`. On both populations the label is exactly the depth-excluded eligible set (`LABEL_VERIFICATION`):

| Population / arm | Eligible | Structurally scored | Label count | Equals depth exclusion |
|---|---:|---:|---:|---|
| S01 V3-A (K_R 10) | 1,161 | 399 | 762 | yes (1,161 − 399) |
| S01 V3-AB (K_R 24) | 1,161 | 880 | 281 | yes (1,161 − 880) |
| R23 V3-A | 3,268 | 590 | 2,678 | yes |
| R23 V3-AB | 3,268 | 1,414 | 1,854 | yes |

The V4-07 ledger uses one label, `ELIGIBLE_NOT_ADMITTED`, for all arms. For the GEN-ACQ arm it refers to the Tier-2 slot budget, which is correct. For the V3 arms it refers to structural depth, not admission, and the V4-07 Step 0 narrative treated V3 counts as admission-stage in one place. Its conclusions do not rely on the V3 label, so they stand. The V4-07 registered ledger is unchanged; the corrected label definitions are in `V4_02G_LABEL_VERIFICATION_V01.json`.

**Strong residual accounting (R23, 101 historical-denominator pairs plus the four Q43 pairs):**

| Arm | Undelivered strong | Stage (first failing) |
|---|---:|---|
| Frozen Gen | 9 | coverage floor 7 (S1); menu 2 (S2) |
| GEN-ACQ v02 | 9 | Tier-2 slot budget 6; df gate 2; quality gate 1 |
| V3-A (K_R 10) | 4 depth | Q10/057, Q44/139, Q51/009, Q56/199 |
| V3-AB (K_R 24) | 2 depth, 1 payload | Q51/009, Q56/199 depth; Q44/139 payload (tier 0 in pool, menu, not delivered) |

## 4. Named residual cases

Stages 1–7 for each named case are in `V4_02G_RESIDUAL_GEOMETRY_LEDGER_V01.json` (`frozen_floor_missed_named_cases_and_chains`). Summary:

| Case (grade) | Frozen | GEN-ACQ v02 | V3-A / V3-AB | Dominant cause |
|---|---|---|---|---|
| Q10 / DOC-057 (2) | C 0.290, tier 1, lost at menu | Tier-2 eligible, C 0.121, slot cap | V3-A depth; V3-AB delivered | Ordering and depth (V3-AB recovers) |
| Q44 / DOC-139 (2) | delivered | tier 1, delivered | V3-A depth; V3-AB payload loss | Depth (V3-A); payload (V3-AB) |
| Q51 / DOC-009 (2) | delivered | Tier-2 eligible, C 0.098, slot cap | depth under V3-A and V3-AB | Low lexical mass; depth at every K tested |
| Q56 / DOC-199 (3) | delivered | Tier-2 eligible, C 0.118, slot cap | depth under V3-A and V3-AB | Low lexical mass; depth at every K tested |
| Q22 / DOC-060 (2) | C 0.250, tier 1, lost at menu | df gate fail (min df 149 of 200) | not in inventory | Eligibility (df, ACQ and V3) on common-term evidence |
| Q45 / DOC-196 (2) | C 0.048, floor miss | quality gate fail (visible 0.065 < 0.08) | not in inventory | Quality gate |
| Q56 / DOC-200 (2) | C 0.185, floor miss | df gate fail (min df 142) | not in inventory | Floor (frozen) and df gate (ACQ and V3) |
| Q30 / DOC-028 (2) | C 0.19999998807, floor miss | tier 1, delivered | delivered | Floating-point boundary, recovered by ACQ and V3 |
| Q30 / DOC-027 (2) | C 0.16, floor miss | Tier-2 eligible, slot cap | tier 1, delivered (V3) | Floor (frozen); slot budget (ACQ) |
| Q05 / DOC-027 (2) | C 0.182, floor miss | Tier-2 eligible, slot cap | delivered (V3) | Floor (frozen); slot budget (ACQ) |
| Q10 / DOC-168 (3) | C 0.194, floor miss | tier 1, delivered | delivered | Floor (frozen); recovered by ACQ |
| Q45 / DOC-102 (2) | C 0.143, floor miss | tier 1, delivered | delivered | Floor (frozen); recovered by ACQ |
| Q55 / DOC-037 (3) | delivered | Tier-2 eligible, slot cap | delivered (V3) | Slot budget (ACQ only) |

**Q30 / DOC-028, the floating-point case.** The group count is 25 and the recorded sum of group qualities is 5, so the exact rational coverage is 5/25 = 0.2 (DERIVED). The recorded value is 0.19999998807, which is 1.19 × 10⁻⁸ below the exact value and 1.49 × 10⁻⁸ below the stored floor `f32(0.2) = 0.20000000298`. The discrepancy is accumulation error in the incremental `+= (q − prev_q) · r` updates, not display rounding and not the floor constant. Equality at 0.2 is admitted for the 293 other candidates whose computed coverage is exactly `f32(0.2)`. The ACQ and V3 arms recover Q30/028 through different coverage values, so it is not headroom beyond the existing arms. Changing the frozen arithmetic would break historical parity and is not authorized.

## 5. Mathematical decomposition

### 5.1 G-D — denominator

- Frozen coverage divides by all groups, including groups with no postings. Absent corpus vocabulary therefore lowers coverage in the same way as an unmet obligation. The two are not distinguished in any record.
- The engine's exact per-query OOV count is **not exported** for frozen Gen. An exact-token reconstruction agrees with the engine's ACQ counter on only 32 of 59 queries, because the engine also counts stem, alias and morph matches as present. The reconstruction therefore overstates OOV.
- Denominator-only counterfactual (uniform, OOV removed, reconstructed): among frozen touched rows with `0 < C < 0.2`, the upper-bound crossings are **1,100 grade 0, 10 contextual and 2 strong**, out of 6,652, 39 and 7 respectively (OFFLINE_DIAGNOSTIC). Because the reconstruction overstates OOV, the true crossings are at most these numbers.
- The effect is the same pattern as the floor removal in H11. The 2 strong crossings come with about 550 grade-0 admissions each, against a Tier-1 strong rate of 18.6% (§5.3).

### 5.2 G-W — weighting

- Visible rarity weights versus uniform weights on the same candidates: frozen versus ACQ **strong delivered**: 92 versus 92. ACQ **lost** Q51/009, Q55/037 and Q56/199, and **gained** Q10/168, Q30/028 and Q45/102 (DERIVED from the G0 deliveries). The net is zero.
- For the same candidate, the two coverages can move in opposite directions by large amounts. Q56/200: uniform 0.185 (floor miss), denominator-only 0.25, visible 0.032. Q10/057: uniform 0.290, visible 0.121. Q45/102: uniform 0.143, visible 0.295.
- Per-group weights are **BLOCKED_BY_TELEMETRY**. The engine does not export them, so it is not possible to say which query groups drive the visible-weight reshuffle. The system does not license the inference that a rare term is important or that a common term is unimportant; the swap is the only supported finding.

### 5.3 G-E — eligibility

Gate populations on GEN-ACQ v02 touched rows (R23), by recorded tier and gate:

| Gate outcome | Strong | Contextual | Grade 0 | Strong rate |
|---|---:|---:|---:|---:|
| Tier 1 (C ≥ floor) | 90 | 123 | 270 | 18.6% |
| Tier-2 eligible | 8 | 88 | 2,689 | 0.29% |
| df gate fail | 2 | 5 | 4,227 | 0.05% |
| Quality gate fail | 1 | 14 | 2,794 | 0.04% |

The floor is the strongest discriminator in the geometry. The df and quality gates remove 7,043 candidates with 3 strong witnesses. The eligibility-limited strong losses (Q22/060, Q56/200, Q45/196) are real but small, and the gates are doing their designed job on grade-0 evidence. No separate correspondence-quality loss was identified beyond the quality gate.

**Exact floating-point comparisons at eligibility boundaries.** Across 293 frozen rows at `C = f32(0.2)` the comparison is consistent with the real-valued comparison (no flips); the only boundary anomaly is Q30/028 (§4).

### 5.4 G-P — inspection priority

Pre-structural capture on the recorded eligible inventory (R23, OFFLINE_DIAGNOSTIC), strong witnesses captured in the top K:

| Ordering | K=10 strong | K=10 contextual | K=24 strong |
|---|---:|---:|---:|
| V3-0 tiered (tier, L·C²) | 91 | 134 | 95 |
| V3-A continuous (L·s(C)) | **94** | 141 | 96 |
| Lexical only (L) | 94 | 146 | 96 |
| Coverage only (C) | 91 | 128 | 95 |
| L·C (linear) | 92 | 137 | 95 |
| L·C² without tier | 91 | 135 | 95 |
| Relevance oracle (ceiling) | **98** | 208 | 98 |

- The continuous ordering already captures the most strong witnesses that any coverage-aware key captures. Lexical mass alone does as well. Coverage contributes little because the γ floor bounds its influence to a 4× range against lexical mass that varies about 10×.
- The V3-0 to V3-A change (+3 strong at K=10) is the realized decoupling, and it is already in the current V3 arm.
- Same-query competitors for the four V3-A depth losses: Q10/057 ranks 21 of 67 eligible and its top 10 contains 4 strong witnesses; Q44/139 ranks 17 of 70 (top 10 has 1 strong); Q51/009 ranks 29 of 61 and its top 10 contains 0 strong; Q56/199 ranks 25 of 53. The competitors for Q10/057 include correctly admitted strong witnesses, and the displaced Q51/009 and Q56/199 sit below grade-0 candidates in lexical mass.
- **Coherence components are BLOCKED_BY_TELEMETRY.** Only the lexical mass and the coverage fraction are exported, so it is not possible to test whether the positional coherence components separate relevant from non-relevant candidates among the eligible inventory.

## 6. Preservation controls (status)

Nothing was implemented, so no control was perturbed. The controls the owner listed, and what this step establishes about each:

- **Exact identifier correspondence.** Unchanged by any proposal here. The Q29 posting case belongs to V4-07R and T2a, and the compound keys were not modified.
- **Historical role-swap margins.** Role-swap controls (Q15–Q20, grade 0) are untouched by any proposal here.
- **Ordinary lexical retrieval, strong witness retention, multi-witness completeness, compact delivery, zero-visible-query handling.** Not affected: no operator is proposed.
- **Beta attachment information boundary.** Unchanged. The beta records are identical in content and tie on score; no coverage or ordering change was examined that would give them identity credit.
- **Legitimate observation, relevance and identity equivalence.** Kept separate throughout: the offline oracle and the counterfactuals use relevance labels only as diagnostics, and no candidate is credited for identity.

## 7. Limits

- The frozen posting set, frozen per-pair eligibility and V3 structural scores are not exported. Frozen OOV counts are reconstructed and overstate absent groups.
- Oracle and counterfactual numbers are offline diagnostics. They bound headroom and do not represent a runtime policy.
- The S01 population is exposed diagnostic material; the R23 population is exposed and AI-annotated. Neither is a tuning population.
- The IDF blend and the historical art identifiers were not verified against a registered result.

## 8. Telemetry that would close the gaps

These are additive, read-only accessors. They are measurement, not an operator, and they are the only items needed to sharpen G-D, G-W and G-P:

1. Per-group winner qualities and per-group weights `r_g` (visible and uniform), per query and per touched document.
2. Frozen exact OOV group count per query (groups with no winner) and the frozen group count.
3. Positional coherence components (prox, ord, phr, seg, f_cov) per structurally scored candidate.
4. V3 structural final scores for the scored pool.

## 9. Files

- `V4_02G_SOURCE_EQUATION_MANIFEST_V01.json`
- `V4_02G_HISTORICAL_OPERATOR_MATRIX_V01.json`
- `V4_02G_RESIDUAL_GEOMETRY_LEDGER_V01.json`
- `V4_02G_GEOMETRY_RAW_V01.json` (raw counterfactuals, ordering captures, competitors, boundary)
- `V4_02G_LABEL_VERIFICATION_V01.json` (ELIGIBLE_NOT_ADMITTED check)
- `V4_02G_GEOMETRY_ANALYSIS.py`, `V4_02G_BUILD.py` (read-only)
- `V4_02G_EXPERIMENT_PROPOSAL_V01.md`, `V4_02G_STEP0_RECEIPT_V01.json`

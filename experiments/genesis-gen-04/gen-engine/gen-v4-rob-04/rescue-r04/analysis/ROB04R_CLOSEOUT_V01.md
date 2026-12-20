# ROB-04R · Geometry of Delivery · Scientific Closeout V01

Status: **Developmental, mechanical only.** Exposed development population (12 roots, 48 needs, 96 formulations, 39 quotes, 78 quote × formulation evaluations). Not independent confirmation. Not intervention qualification. **Stage 7 deferred: no semantic claim is made.** Mechanical delivery is not semantic sufficiency.

Contract: `contracts/ROB04R_EXPERIMENTAL_CONTRACT_V01.md`. Reference integrity: `analysis/reference_integrity.json` (all checks passed). Documentary correction: `../census-w1h32/outputs/CENSUS_CLOSEOUT_V01_CORRECTION_02.md`.

## 1. Execution and integrity

- Four arms (G00, G01, G10, G11), each 96 invocations, each run once. 384 invocations total. No retry, no rerun, no segmentation change inside an arm.
- Reference integrity passed: parent source matches the RG01 manifest (42/42); 256-token packet rebuild is byte-identical; G00 reproduces RG01 Pass A, B and C delivery identities on 96/96 queries; G00 reproduces RG01 Pass C stage fields on 96/96; upstream fields of G01 equal G00 and G11 equal G10 on 96/96.
- The G00 reproduction means the 256 geometry and budget 1500 path is the same as the RG01 native reference.

## 2. Headline mechanical result (78 quote × formulation evaluations)

| Arm | Geometry | Budget | Fully delivered | Partial | Entirely missing | Lost at eligibility / structural / delivery | Historical losses recovered (of 28) | Historical successes lost | Net |
|---|---|---:|---:|---:|---:|---|---:|---:|---:|
| G00 (reference) | 256 | 1500 | 50 | 1 | 27 | 9 / 1 / 18 | — | — | — |
| G01 | 256 | 1536 | 53 | 0 | 25 | 9 / 1 / 15 | 3 | 0 | +3 |
| G10 | 128 | 1500 | 62 | 3 | 13 | 9 / 3 / 4 | 16 | 4 | +12 |
| G11 | 128 | 1536 | 63 | 3 | 12 | 9 / 3 / 3 | 16 | 3 | +13 |

Need-level complete mechanical delivery (36 needs with evidence; complete means all designated quotes fully delivered):

| Arm | Formulation 1 | Formulation 2 | Both formulations |
|---|---:|---:|---:|
| G00 | 21 | 25 | 17 |
| G01 | 23 | 26 | 20 |
| G10 | 29 | 28 | 25 |
| G11 | 29 | 29 | 26 |

Fully delivered by formulation (of 39 quotes each): G00 23 / 27; G01 25 / 28; G10 31 / 31; G11 31 / 32.

Covering-window delivery fraction (delivered covering windows ÷ all covering-window instances across the 78 evaluations): G00 0.655; G01 0.690; G10 0.810; G11 0.821.

The 12 needs without designated evidence remain in the workload. They are not counted as successes or failures.

## 3. Mechanism-level observations

**Capacity (budget 1500 → 1536).** At 256-token windows, the change adds 3 fully delivered evaluations and removes none. It changes the delivered set in 75 of 96 queries, almost entirely by adding windows (75 windows added, 1 removed). Six full windows total 1,536 tokens, so the larger budget admits a sixth full window in most queries. Because the same change also alters the packer's normalised cost term, this is a budget-and-cost change, not a pure capacity change (contract §6). At 128-token windows the same change adds 1 (G10 → G11) with no new loss: G11 keeps `nodejs-event-loop-N2` f2, which G10 loses, and loses nothing that G10 keeps. The delivered sets changed in 80 queries (81 windows added, 1 removed).

**Geometry (256 → 128 at budget 1500).** The window change is large in the native structure:
- Touched population rises from 35.4 to 68.7 windows per query.
- Eligible inventory rises from 15.9 to 28.5 per query.
- Queries hitting the structural depth cap of 24 rise from 19 to 41 of 96.
- Delivered items rise from 5.1 to 10.7 per query; delivered tokens from 1,287 to 1,364.

Mean delivery utilisation rises from 0.86 to 0.91 at budget 1500, and the smaller windows let more quotes fit within the menu.

**Eligibility is geometry-dependent, not fixed.** The count of eligibility losses stays at 9 in every arm, but the set changes. Relative to G00, G10 and G11 recover three eligibility losses (`arxiv-2310.11511-N1` f1, `arxiv-2401.04088-N2` f2, `pep0582-N2` f1) and introduce three new ones (`arxiv-2401.04088-N2` f1, `pep0582-N3` f2, `rfc4648-N3` f1). Smaller windows change document frequency and visible coverage, so some windows cross the tier-1 threshold in one direction and others in the other. The causes of the swaps are not observed directly (min-df and visible coverage are not exported; §5).

**Structural selection regressions.** At 128-token windows, two evaluations now lose at the structural depth cap. `arxiv-2310.11511-N1` f1 was an eligibility loss under G00 and is now eligible but not selected. `arxiv-2310.11511-N3` f2 was fully delivered under G00 and is now eligible but not selected, so it is a regression. Structural losses rise from 1 to 3. This is the depth-cap mechanism: more eligible candidates compete for the 24 slots.

**Delivery-stage losses fall.** Delivery losses fall from 18 to 15 (G01), 4 (G10) and 3 (G11). Most recoveries occur in the 128 geometry. This is consistent with smaller covering windows fitting the budget more easily, but that mechanism was not tested directly. Four historical successes are lost at G10 (`arxiv-2401.04088-N2` f1, `nodejs-event-loop-N2` f2, `pep0582-N3` f2, `rfc4648-N3` f1). Three of them are the eligibility swaps above, and one is `nodejs-event-loop-N2` f2, which G11 keeps.

**Cross-window completeness.** Six evaluations span more than one window in both geometries. Fully delivered counts among them are 4 (G00), 5 (G01), 3 (G10) and 3 (G11). The 128 geometry therefore increases total mechanical delivery while reducing completeness on multi-window spans. The partial-delivery rows at 128 (`arxiv-2401.04088-N2` f1 and f2, `pep0582-N3` f2) are the main cross-window regression. These are reported as limitations of the windowed representation for those spans.

**Root and formulation distribution.** Historical recoveries at G10 and G11 are spread across nine roots (sqlite-atomiccommit 4, arxiv-2401.04088 3, and 1–2 each for the others). Historical successes lost at G10 fall in four roots, one each (arxiv-2401.04088, rfc4648, pep0582, nodejs-event-loop); no root loses more than one. Formulation 1 gains 10 and loses 2 at G10; formulation 2 gains 6 and loses 2. Full tables: `outputs/paired_rescue_ledger.json`.

## 4. Factorial analysis (descriptive; exposed development set)

| Effect | Value (evaluations) |
|---|---:|
| Capacity at 256 (G01 − G00) | +3 |
| Capacity at 128 (G11 − G10) | +1 |
| Geometry at 1500 (G10 − G00) | +12 |
| Geometry at 1536 (G11 − G01) | +10 |
| Geometry × capacity interaction | −2 |

Interpretation: under this developmental set, geometry dominates capacity. Capacity adds a little at each geometry, and it adds less when geometry is already smaller. These are descriptive comparisons on the exposed population used to choose the arms. They are not independent generalisation evidence.

## 5. Observation refinement (requested in contract §7)

Investigated whether existing native interfaces expose the requested observations:

- **Min-df ratio:** computed inside the parent by `min_df_ratio` (`gen-engine-scale-w1/src/direct_runtime.rs`, private to the crate). Not exposed through the public API. **Unavailable** in this expedition.
- **Visible coverage:** held in a private scratch structure (`cov_visible`). **Unavailable.**
- **Eligibility branch and backfill decisions:** the tier decision is internal. Only the resulting inventory is exported. **Unavailable** as decisions; the inventory itself is observed.
- **Eligible and admitted order:** the inventory list is exported, but its order was not analysed here. The admitted order during packing is not exported; the final delivered list is. **Partially available.**
- **Structural selection rank:** selected membership is exported; rank within the selection is not. **Unavailable.**
- **Packing order, marginal gain, relevance contribution, per-window normalised cost, remaining budget before each packing decision:** internal to the packer. **Unavailable.** The end-state remaining budget is reconstructible from delivered windows and budget.

No diagnostic copy of the parent was built. Building one would require a patched engine copy and a fresh observational-parity check, which is outside this bounded expedition. Missing observations are reported as unavailable and no value was fabricated. The mechanism-level statements in §3 therefore rest on exported set membership and on the frozen budget arithmetic.

## 6. Oracle feasibility (offline, designated coordinates; not a native policy)

| Arm | Individually feasible, menu-constrained (of 78) | Native achieved (of 78) | Opportunity | Joint feasible, menu-constrained (of 72 need × formulation queries) |
|---|---:|---:|---:|---:|
| G00 | 68 | 50 | 18 | 63 |
| G01 | 68 | 53 | 15 | 63 |
| G10 | 66 | 62 | 4 | 61 |
| G11 | 66 | 63 | 3 | 61 |

Every quote is individually feasible under the budget when its covering windows are unconstrained by the menu (78 of 78 in every arm). Joint feasibility is evaluated on the union of covering windows per need and formulation; it accounts for shared windows and multi-window quotes. The joint numbers are counted per need × formulation query, so they are not directly comparable with the 78-evaluation counts.

The residual opportunity at 128 tokens is small (3–4 quotes). At 256 tokens it is larger (15–18 quotes). This is an upper bound. It is not a feasible native policy, and the native packer has no obligation-aware ordering.

## 7. Resource economics (single unisolated run per arm; descriptive)

| Measure | G00 | G01 | G10 | G11 |
|---|---:|---:|---:|---:|
| Passages (windows) | 430 | 430 | 857 | 857 |
| Index construction, sum over 12 roots (ms) | 89.9 | 88.7 | 92.5 | 96.3 |
| Retained allocation per root, mean (bytes, allocator live delta) | 647,860 | 647,860 | 671,149 | 671,149 |
| Touched per query, mean | 35.4 | 35.4 | 68.7 | 68.7 |
| Eligible inventory per query, mean | 15.9 | 15.9 | 28.5 | 28.5 |
| Structural selection per query, mean | 13.8 | 13.8 | 19.2 | 19.2 |
| Acquisition per query, mean (ms) | 0.044 | 0.044 | 0.045 | 0.044 |
| Select and pack per query, mean (ms) | 0.008 | 0.008 | 0.012 | 0.014 |
| Delivered items per query, mean | 5.1 | 5.9 | 10.7 | 11.5 |
| Delivered tokens per query, mean | 1,287 | 1,485 | 1,364 | 1,471 |
| Delivery utilisation (delivered tokens ÷ budget), mean | 0.86 | 0.97 | 0.91 | 0.96 |

Limitations: single unisolated runs, so timings are descriptive and do not establish a latency improvement. The counting allocator is present in every arm. Private and resident memory are unavailable. "Retained allocation" is an allocator live-byte delta per root build, not a serialised index size. Index build time and per-query time are not differentiated between geometries beyond noise.

Note on the 128 geometry's larger footprint: it has 2× the passages but only about 4% more retained live bytes per root, which is plausible because the source text is stored once and the window count adds mainly indexing structure. This is not separately measured and is recorded as an observation.

## 8. Scientific findings

1. Geometry is a stronger lever than capacity in this developmental set. Moving from 256 to 128 tokens at budget 1500 adds 12 fully delivered evaluations and recovers 16 of the 28 historical losses, at a cost of 4 historical successes.
2. A budget increase to 1536 adds a small but regression-free gain at 256 tokens (+3, no historical successes lost). It mainly admits a sixth full window.
3. The 128 geometry's gains come with two mechanisms that the 256 geometry does not show: structural depth-cap binding (19 → 41 queries) and eligibility swaps (three recovered, three new). These are the residual mechanisms carried forward.
4. Cross-window completeness falls at 128 tokens (4 → 3 fully delivered multi-window spans, out of 6).
5. The oracle opportunity is 15–18 quotes at 256 and 3–4 at 128. Most of the 128 gain is already achieved natively.
6. Min-df, visible coverage, packing objective terms and structural rank were not observable through existing interfaces. The eligibility and depth-cap mechanisms are therefore observed, not fully explained.

## 9. Disposition

Per contract §14: the 128-token geometry produces a positive mechanical result on the exposed development set, with explicit regressions. It is banked as developmental evidence for subsequent Index Geometry and Evidence Geometry research, together with its limitations. Nothing is promoted to genesis-core. No further optimisation is run. The candidates are not treated as final settings.

**Camp III disposition (proposed):** `CAMP_III_ROB04R_MECHANICAL_RESCUE_GEOMETRY_POSITIVE_WITH_REGRESSIONS_CLASSIFIED__CAPACITY_MINOR__STAGE7_DEFERRED__NO_PROMOTION`

## 10. Open research questions (carried forward, not authorised here)

1. What determines the min-df and visible-coverage values that flip windows across the tier-1 threshold at 128 tokens? Requires an isolated diagnostic copy with observational-parity checks.
2. Would an obligation-aware packing order, or a depth-cap tie-break, recover the two structural regressions? (Oracle upper bound only; no native policy is implied.)
3. Does the 128 geometry's cross-window regression reflect representation loss at span boundaries, or a packing effect? Requires a targeted test on multi-window spans.
4. Is the geometry effect robust outside the exposed development set? Requires a separately authorised held-out population. No audit or reserve material was used here.
5. Stage 7 semantic assessment of the 78 evaluations remains outstanding. Mechanical delivery does not establish that the delivered evidence supports the obligations.

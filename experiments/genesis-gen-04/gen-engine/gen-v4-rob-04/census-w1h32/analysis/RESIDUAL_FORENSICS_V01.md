# RG01 Native Residual Forensics V01

Status: **Offline analysis of frozen census outputs.** No GENESIS query was run, and no pass was repeated. Stage 7 is deferred, so nothing here claims semantic correctness or sufficiency. Causal labels follow the classification in §8. Source closeout: `outputs/CENSUS_CLOSEOUT_V01.md`. Documentary correction: `outputs/CENSUS_CLOSEOUT_V01_ADDENDUM_01.md`.

Scripts: `analysis/residual_analysis.py`, `analysis/residual_stats.py`. Atlas: `analysis/evidence_journey_atlas.json`.

## 1. Native stage structure (verified from source and from the frozen records)

Measured nesting, true in all 96 answered queries: touched ⊇ inventory ⊇ scored = selected = menu ⊇ delivered.

- **Touched** (`touched_coverage_into`): lexical coverage. Mean 35.4 windows per query.
- **Inventory** (`v3_inventory_into`): the eligible population E. Tier 0 requires coverage ≥ floor 0.2. Tier 1 requires coverage > 0, min-df ratio ≤ 0.25, and visible coverage ≥ 0.08. Mean 15.9.
- **Scored = selected = menu** (structural selection, depth 24). Mean 13.8. The menu never excludes anything beyond this selection, so the menu stage is a pass-through here. The selection hits its depth cap of 24 in 19 of 96 queries.
- **Delivered** (`pack_direct_into`): a greedy packer over the menu. It admits a window only if its token count fits the remaining token budget (1,500) and its byte length fits the remaining byte budget (32,768). Mean 5.1 windows.

Packer ordering, under the Gen profile's packer branch (alpha 0.10, beta 0.25), is `(marginal gain + 0.10·relevance) / cost`, where `cost = tokens/1500 + 0.25·bytes/32768` (floored at 1e-4). The marginal-gain and relevance terms are not exported, so the ordering cannot be reproduced offline.

## 2. Denominators (kept separate)

| Level | Count | Notes |
|---|---:|---|
| Needs | 48 | 36 have located evidence quotes; 12 have none (obligation NONE) |
| Quotes | 39 | all located exactly in source |
| Quote × formulation | 78 | 36 needs × 2 formulations, from the 39 quotes |
| Covering windows | 32 distinct | 8 are shared by more than one quote |
| Window instances in evaluations | 19 delivery-stage, 10 pre-delivery | one evaluation can contain more than one lost window |

## 3. Evidence journey (78 quote × formulation evaluations)

| Outcome | Count |
|---|---:|
| Fully delivered (all covering windows delivered) | 50 |
| Lost before inventory (not eligible) | 9 |
| Lost at scored stage (eligible, not structurally selected) | 1 |
| Lost at delivery (menu member not packed) | 18 |

Control arm: the 50 fully delivered evaluations. Their journey is the same as the others up to the packer. Their windows are in the eligible inventory and the structural selection, and they fit the end-state budget.

## 4. Scored-stage residuals (10 losses)

The earlier closeout labelled these "scored", but that label merged two different stages. Under the native nesting, nine are **eligibility** losses and one is a **structural** loss.

**Nine eligibility losses (first missing: inventory).** Each window is touched but not in the eligible inventory. Each has coverage between 0.054 and 0.19, below the floor of 0.2, so it is tier 1. It fails the tier-1 test on min-df ratio or on visible coverage. The record does not export either value, so the sub-cause is **observed but unexplained**. The coverage values are:

- 0.054 (rfc4648 N2) and 0.075 (sqlite N3) for two windows; 0.134 to 0.190 for the other windows.

The lost windows are touched, so **missing lexical accessibility** is not observed. No evaluation failed at the touched stage.

**One structural loss (first missing: scored).** arxiv-2310.11511 N1, formulation 2, window 5. The window is eligible (in inventory) and was not selected. Its query selected 24 candidates, the full depth. This is a **depth-cap** loss: a candidate beyond the 24-slot structural selection. Its rank within the selection is not exported.

Query coverage cannot be separated from eligibility in these records, so **insufficient query coverage** is not separately observed.

## 5. Delivery-stage residuals (18 losses, 19 window instances)

All 19 lost window instances are **full 256-token windows**. Each was in the menu. Each was excluded at the end of packing because its token count exceeds the remaining budget.

- Remaining token budget at the end state: 220 for 18 instances, 70 for 1 instance.
- Confirmed by the packer's own rule: the end state admits no further menu window (see §1). No instance fits the end-state budget, so **no packing anomaly** was found.
- Arithmetic: six full 256-token windows total 1,536 tokens, which is above 1,500. A single answer can hold at most five full windows (1,280 tokens), leaving 220 tokens, which is too few for any further full window.
- Full windows delivered per answer: 5 in 88 answers, 4 in 6, 3 in 1, 1 in 1. Answers with 6 delivered items include short remainder windows.

**Confirmed causal classification:** the 19 losses are budget exclusions. They result from the 256-token window size under the 1,500-token budget.

**Consequence for interpretation:** these losses reflect the frozen window geometry and budget. They are not evidence that the source lacks the obligation. The owner-chosen window size (256, fixed) caused them, not the evidence.

**Oracle opportunity (upper bound, not a native policy):** for each of the 18 delivery-stage evaluations, the covering windows total 256 to 512 tokens, and each set fits the 1,500-token budget on its own. Delivering them would require displacing other delivered windows. Whether this is achievable across several quotes was not computed, because it needs obligation information the native packer does not have.

## 6. Formulation sensitivity

Need level (36 needs with located evidence):

- 17 needs delivered under both formulations.
- 12 needs delivered under one formulation only.
- 7 needs lost under both formulations.

Quote level (39 quotes):

- 19 delivered under both formulations.
- 12 split by formulation.
- 8 lost under both formulations.

Of the 12 split quotes:

- 5 are **eligibility-sensitive**: one formulation loses the window at inventory (3 where formulation 1 loses, 2 where formulation 2 loses). The query changes whether the window meets the tier-1 test.
- 7 are **budget-sensitive**: one formulation delivers the window and the other loses it at delivery (5 and 2 in each direction). The formulation changes which windows compete for the five full-window slots.

These are observed differences. Their underlying cause is not isolated.

## 7. Cross-window and shared-window evidence

- **Shared windows:** 8 windows cover more than one quote, drawn from 6 roots (arxiv-2309.00267, arxiv-2401.04088, go-memory-model, pep0582, pep0665, sqlite-atomiccommit). Sharing alone does not explain losses. Its effect is not separated.
- **Multi-window evaluations:** 6 evaluations span more than one window.
  - 4 fully delivered: arxiv-2401.04088 N2 f1, sqlite-atomiccommit N2 f1, pep0582 N3 f1 and f2.
  - 1 lost in both windows: arxiv-2401.04088 N2 f2.
  - 1 partly delivered (one of two windows): sqlite-atomiccommit N2 f2. Partial delivery of multi-window evidence is recorded explicitly. It is not counted as satisfied.
- **Quotes split across windows:** the 6 multi-window evaluations come from 3 quotes, each in two formulations.
- **Geometry effect:** a 256-token window is large relative to the 220 tokens left after five windows. Smaller windows would change the packing arithmetic. This is a hypothesis, not tested here.

## 8. Causal classification

**Confirmed (record and code agree):**

1. 19 delivery-stage window losses are budget exclusions at the end state, caused by the 256-token window size under a 1,500-token budget (§5).
2. 9 eligibility losses are windows below the coverage floor (0.2) that fail the tier-1 test (§4).
3. 1 structural loss is a depth-cap exclusion at 24 selected candidates (§4).

**Observed, cause not isolated:**

- Which tier-1 test fails (min-df or visible coverage). Those values are not exported.
- Formulation sensitivity (§6). Differences are observed, not explained.
- Multi-window partial delivery (§7). Observed for two evaluations only.

**Not observed in this run:**

- Missing lexical accessibility (no evaluation was lost at the touched stage).
- Eligibility failures among the 1,873 non-eligible touched windows beyond the 9 cited. These were not evaluated against any quote.
- Representational limitations. Stage 7 is deferred, so semantic adequacy is not assessed.

**Hypothetical (not testable offline):**

- Whether a different packing order (or a different window size) would recover the 18 delivery-stage losses. This needs changed budgets or a new measurement.
- Whether the 9 eligibility losses are recoverable under a different floor or tier-1 threshold.

## 9. Unavailable observations

Not exported by the census: the admitted prefix with masks, the min-df and visible-coverage values per window, marginal gain, relevance, packing objective, normalised cost terms, per-window packing order, and the pack summary. Stage 7 semantic assessments. These limit §4 and §5 to the classifications above.

## 10. Research recommendations

1. Export the tier-1 inputs (min-df ratio and visible coverage) for touched windows in a new, separately authorised run. This resolves the sub-cause of the nine eligibility losses.
2. Export the packer's per-window objective and packing order, to test whether the delivery losses would change under a different ordering. This is a new run, not an offline analysis.
3. Complete Stage 7 with an assessor, then score the 50 fully delivered evaluations against their obligations. Mechanical delivery is not semantic sufficiency.
4. Test window size as a separate experiment (for example 128 tokens), with the budget unchanged. It is not authorised here.
5. Treat the shared-window and multi-window results as descriptive until a targeted test exists.

## 11. Camp III disposition (proposed)

Proposed: **CAMP_III_CLOSEOUT_MECHANICAL_WITH_RESIDUALS_CLASSIFIED__SEMANTIC_STAGE7_DEFERRED__NO_CAUSAL_CLAIM_BEYOND_§8**.

Camp III is the mechanical census closeout. It is complete for stages 1 to 6 and its residuals are classified as in §8. The remaining work (Stage 7 assessment, and any window or budget experiment) needs separate authorisation. The B1 audit remains on hold. G1, G2 and G3 remain unpassed.

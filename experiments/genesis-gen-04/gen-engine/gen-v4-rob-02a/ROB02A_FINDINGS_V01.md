# ROB-02A Findings v01: Typed Relationship Compatibility (Relation Ridge)

Status: exploratory, controlled and developmental. Offline. Review kind: `ai_only` throughout (single author for contract, operator, instrument, natural annotations and reference labels). No native GENESIS code, state, score or artifact was read or changed (H8). No native retrieval gain is claimed. ROB-01C is not authorized and was not run.

## What was run

- Operator `analysis/rob02a_operator.py` frozen before instrument generation (SHA-256 `c84d4521…136f`; receipt `receipts/ROB02A-OPERATOR-FREEZE-v01.json`).
- Development instrument: 24 roots, 1209 witnesses (Q-basic and Q-crowded menus).
- Fresh audit instrument: 24 roots, 1233 witnesses, disjoint name pools and different seed.
- Natural typed panel: 12 roots, 33 manually annotated witnesses from the pinned ROB-01B-N candidate lines. Annotated before the natural run.
- One audit run for Experiments A and B and the controls (`raw/rob02a/`). Run freeze in `raw/rob02a/run_freeze.json`.

## Experiment A: compatibility against the constructed reference

Bearing F1 against the strong label (SUPPORT, OPPOSE or CONFLICT for an answering binding; 116 strong labels in each controlled split).

| Arm | Dev F1 | Dev hard-negative false bearing | Audit F1 | Audit hard-negative false bearing |
|---|---:|---:|---:|---:|
| B entity set | 0.282 | 592/596 | 0.283 | 589/593 |
| P + predicate | 0.328 | 476/596 | 0.329 | 473/593 |
| O + ordered roles | 0.414 | 328/596 | 0.414 | 328/593 |
| S + scope, granularity, time | 0.547 | 192/596 | 0.547 | 192/593 |
| F full operator | 1.000 | 0/596 | 1.000 | 0/593 |

- Full operator (F): exact six-state match 1209/1209 on dev and 1233/1233 on audit. Exact state and reason match on both. Unsupported evidential commitments: 0 on both.
- Identifier-substitution control: 0 mismatches on dev (1209 witnesses) and audit (1233 witnesses).
- Per-stratum audit F exactness: 196/196, 205/205, 241/241, 198/198, 201/201, 192/192 across R1 to R6.

Read these numbers with the construction in mind. Each controlled stratum's hard negatives are built to differ in the field that the next arm adds, and the reference states were written before the operator ran by the same author who wrote the operator. The F result shows that the operator recovers the constructed states. It does not show that the constructions match real retrieval demand.

## Natural-source typed panel

- 33 annotated witnesses, 5 strong labels.
- F: 33/33 exact state match, 0 unsupported commitments.
- B: 5 TP, 18 FP. P, O, S and F: 5 TP, 0 FP.

The natural result counts annotated observations, not extraction. 27 of the 33 annotated natural lines carry unsupported predicates such as `interacts_with`, `section_link`, `split` and `composes_with`, which the vocabulary does not support, so they are correctly left UNRESOLVED. One more (N12, `merged_into` against `supersedes`) is a PREDICATE_MISMATCH. The panel is small, its menus are 2 to 6 lines, and the annotations are AI-only by the same author. Treat it as a consistency check on annotated observations.

## Experiment B: conditional selection on crowded menus

Evaluator-supplied menus of 32 to 40 candidates, k = 8, reserved compatible slots k_r = 2. Baseline is a native-style lexical top-8 ordering constructed by the evaluator. It is not GENESIS's native ranking.

| Split | Baseline complete answers | Arm F complete answers | Arm F mean ΔV strong | Arm F mean ΔV contextual |
|---|---:|---:|---:|---:|
| Dev (24 queries) | 13/24 | 22/24 | +0.42 | −0.17 |
| Audit (24 queries) | 15/24 | 24/24 | +0.38 | 0.00 |

- Arms B, P, O and S, reserving slots for their own bearing decision, displace no baseline strong evidence and add about 0.04 to 0.08 strong witnesses per query. Their complete-answer counts are 14/24 dev and 17/24 audit.
- Dev contextual displacement under F is −0.17 per query (ΣΔV −1 in R1, −2 in R2, −1 in R6). Audit contextual displacement is zero overall, with one stratum (R5) at +1.
- Selector limitation (R6): two strong witnesses that share one binding can fill both reserved slots and leave the second answer uncovered. This is why dev F reaches 22/24 rather than 24/24.

Cause of the F gain: the reserved selector uses the operator's bearing decision to choose slots. The gain therefore measures how well the operator identifies the strong witnesses on these menus. It is partly circular and is not an independent retrieval measurement.

## Ablation ladder (incremental bearing F1)

| Step | Dev | Audit |
|---|---:|---:|
| Δpred (P − B) | +0.046 | +0.046 |
| Δroles (O − P) | +0.087 | +0.085 |
| Δscope (S − O) | +0.133 | +0.133 |
| Δevidence (F − S) | +0.453 | +0.453 |

These deltas are incremental under this observation contract. They are not minimal information requirements. The largest step is evidence (polarity, modality, provenance, authority), and that step is largely constructed by the R4 and R6 strata. The ordering of steps reflects the construction, not an independently measured dependence.

## Displacement and resource counts

- Displacement by stratum is in `ROB02A_DISPLACEMENT_LEDGER_V01.md`.
- Operator check counts over the audit instrument: B 2744, P 2744, O 3252, S 3252, F 5830. These are operation counts, not latency. No latency or cost claim is made. Witnesses are authored, so acquisition cost is not representative of a runtime extractor.

## Hypotheses

| Hypothesis | Observed result | Status |
|---|---|---|
| H1 Typed predicates improve discrimination beyond shared entities | F1 +0.046 (P over B), dev and audit | Observed on constructed menus; small |
| H2 Ordered binding improves discrimination beyond predicate | F1 +0.086 (O over P) | Observed on constructed menus |
| H3 Scope, granularity, time resolve further collisions | F1 +0.133 (S over O) | Observed on constructed menus; partly by construction |
| H4 Polarity and modality preserve distinctions co-occurrence hides | F1 +0.453 (F over S); F exact on all witnesses | Observed on constructed menus; partly by construction |
| H5 Compatible typed witnesses improve selection under fixed budget | Complete answers 22/24 vs 13/24 dev, 24/24 vs 15/24 audit; ΔV strong positive; dev contextual displacement −0.17 | Observed, but partly circular (operator-chosen slots) |
| H6 Responsibilities are complementary rather than additive | Not tested. No leave-one-out ablation was run in this flight | Not established |
| H7 Authority-bound canonical equivalence participates as a restricted relation | Canonical-key witnesses are in the instrument and F matched them with the frozen ROB-01B-R validator; no separate canonical-only result is reported | Exercised, not separately evaluated |
| H8 Offline isolation | Import and path receipts show only the standard library and the frozen ROB-01B-R validator; no native module, state, score or W1-H/IDX artifact read | Verified by receipts |

## Disclosures and limits

1. Single author, AI-only. The contract, operator, instrument, natural annotations and reference labels share one author. Agreement between F and the labels is an implementation consistency result, not an independent test of the scientific claim.
2. Controlled references are constructed. They test whether the operator recovers constructed states, not whether the constructions match real retrieval demand.
3. Experiment B uses evaluator-supplied menus and a lexical baseline ordering. No native gain is claimed. The F selector's gain is partly circular, as stated above.
4. Natural panel: 12 roots, 33 annotated witnesses, 5 strong labels, manual AI-only annotation. It evaluates conditional computation on annotated observations, not extraction.
5. H6 was not tested. Dev contextual displacement under F is −0.17 per query.
6. The operator draft named in the plan (`ROB02A_DRAFT_PREREGISTRATION_V01.md`) is not in the repository. Design resolutions follow the plan text.
7. Two smoke-test defects were corrected before the operator freeze (swapped matching for directional predicates; a missing canonical operand). See `ROB02A_INTEGRITY_RECEIPTS_V01.md`.
8. FRIZZ-v02 and FIREFLY figures are cited context only. Not verified here. Nothing here depends on them.
9. No claim about latency, cost or superiority over GENESIS.

## Disposition

Dispositions are assigned by the owner from the plan's table. This file reports observations only. The owner decision points are: whether to run a leave-one-out ablation for H6, whether to evaluate the selector on the R6 coverage limitation, whether to build a second independent annotator for the natural panel, and whether ROB-01C is to be authorized (it is not authorized by this flight).

## Files

- `ROB02A_PREREGISTRATION_V01.md`, `ROB02A_RELATION_CONTRACT_V01.md`, `ROB02A_PREDICATE_SIGNATURES_V01.md`
- `ROB02A_COMPATIBILITY_RESULTS_V01.md`, `ROB02A_OBSERVATION_ABLATION_ATLAS_V01.md`, `ROB02A_SELECTION_UTILITY_V01.md`, `ROB02A_DISPLACEMENT_LEDGER_V01.md`, `ROB02A_RESOURCE_FRONTIER_V01.md`
- `ROB02A_REFERENCE_JUDGMENT_LEDGER_V01.md`, `ROB02A_SOURCE_AND_MENU_MANIFEST_V01.md`, `ROB02A_INTEGRITY_RECEIPTS_V01.md`
- Raw outputs: `raw/rob02a/` (`analysis.json`, `exp_a.json`, `exp_a_dev_rows.json`, `exp_a_audit_rows.json`, `natural_rows.json`, `selection.json`, `controls_id_substitution.json`, `resource_ops.json`, `run_freeze.json`)

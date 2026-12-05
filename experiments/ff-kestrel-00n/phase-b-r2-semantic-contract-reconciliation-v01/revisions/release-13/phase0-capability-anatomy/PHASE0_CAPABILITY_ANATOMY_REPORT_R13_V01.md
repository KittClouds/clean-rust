# KESTREL R13 Phase 0: capability anatomy (V01)

Status: **developmental discovery, not qualification or promotion.** AI-only, single operator, not human-adjudicated, not independently verified. DEV only; no QUAL, no protected corpus, no Phoenix/ALEX/QPS/GLiNER/OverGraph, no production integration, no backbone training. Predictions were committed to disk and hash-locked before any scoring step.

## 1. Headline

1. **The scorer was measuring its own labels, not the model, for two headline metrics.** The v03 scorer compared raw cluster-identifier strings (gold `e_item` against predicted `p0003`) when it decided partition exactness and singleton correctness. Those metrics were therefore zero by construction for end-to-end predictions. The earlier R13 report's "0 complete documents", "0 of 160 complete roots" and "singleton accuracy 0" are **measurement artifacts** in the complete-document and singleton claims. The v04 correction is partition-based and passes the invariance tests. The root-level result is still zero (at most two complete documents of 640 in any lane).
2. **The real end-to-end losses in the K2 seed-101 subset, in order:** (a) mention decisions: 53% of gold records survive identity/mention; (b) field and role discrimination: after identity, only 47% of matched records agree on all discrete fields and roles (gold-upstream), and 2% in the native run; (c) evidence selection: 55% of field-correct records (gold-upstream); (d) predicate presence: 74–79%. Candidate exposure (100%), slot count (100%), cap survival (100%) and record assembly given fields and evidence (100%) are not limiting.
3. **Tuple-predicate presence is well learned and well calibrated** (AUC 0.99+, ECE ≈ 0.01). **Record-level confidence is not** (emitted-record AUC 0.48 gold-upstream, ECE 0.68).

## 2. Scorer invariance and the singleton defect (A)

Files: `audit_scorer_invariance_phase0.py`; receipts `SCORER_INVARIANCE_AUDIT_V03_PHASE0_R13_V02.json` and `..._V04_PHASE0_R13_V01.json`; diff `SCORER_V03_TO_V04_DIFF_PHASE0_R13.diff`. (The earlier `..._V01.json` is superseded by V02, which adds the aligned-rename test.)

| Test | v03 (as frozen) | v04 (correction) |
|---|---|---|
| Gold scored against itself, identifiers renamed (640 docs) | complete documents 640 → **0**; singletons 1420 → **0**; partition exact 640 → **0** | 640 → **640**; 1420 → **1420**; 640 → 640 |
| K2 seed-101 predictions, identifiers renamed to the gold identifiers of the same partition | 471 of 640 documents change; complete 0 → 1; partition exact 0 → 5; singletons 0 → 697 | **0 documents change** |
| K2 seed-101 predictions, random renaming | no change (predicted labels never coincided with gold labels, so the test was weak) | no change |

The defect lives in two lines: `cluster_exact` (partition equality by raw label) and `correct_singletons` (label equality). The v04 correction replaces them with partition comparisons. Nothing else in the scorer changed. On all 13 primary locks and both complete gold-upstream lanes, v04 changes only the complete-document, complete-rate and singleton metrics. Boundary, span, coreference, event, relation, complete-record F1 and false merges are identical to v03 (receipt `DEVELOPMENT_METRICS_R13_V04_PHASE0_RESCORE_V01.json`).

Corrected primary values:
- Complete documents (of 640): K2 1, 1, 2; K3 1, 2, 0; K1 0; K0 0. Complete roots: 0 of 160 in every lane.
- Singleton accuracy over matched gold singletons: K2 0.95, 0.96, 0.89; K3 0.84, 0.82, 0.86.
- **Caution:** that denominator counts only matched mentions. K1 scores 30/30, 1/1 and 25/25, because an all-singleton output is correct on the few matched mentions. The honest measure divides by all gold singletons: K2 seed 101 recovers **697 of 1,420 (0.49)**.

## 3. Locked K0_LEX gold-upstream diagnostics (B)

Valid as diagnostics: lock hashes checked, `diagnostic_only` verified, gold entity identity supplied, gold record labels not supplied. Seed 303 is partial (45 of 640 lines) and is **not scored**.

| Seed | Span F1 | Coref F1 | Singletons | Unresolved F1 | Directed rel. F1 | Event F1 | Evidence (normalised) | Complete-record F1 | Complete docs | False merges |
|---|---|---|---|---|---|---|---|---|---|---|
| 101 | 1.000 | 1.000 | 1420/1420 | 1.000 | 0.186 | 0.086 | 0.000 | 0.000 | 0 | 0 |
| 202 | 1.000 | 1.000 | 1420/1420 | 1.000 | 0.201 | 0.072 | 0.037 | 0.033 | 34 | 0 |

The gold-upstream mention, identity and unresolved values are given by construction. Nothing here measures identity or mention discovery.

## 4. K2 seed-101 capability anatomy on a family-balanced 16-root subset (C)

Subset: 16 roots (2 per family B1–B8, random seed 20261130), 64 DEV documents, 116 gold records with all participants resolved (4 further records excluded because a participant is unresolved).

**Reproduction.** The instrumented decoder (`k2_seed101_infer_phase0.py`) reproduces the locked K2 seed-101 full-DEV predictions exactly for all 64 documents. Cached features only; zero encoder forward passes.

**Funnel** (each row is the count surviving that stage; the percentage is conditional on the previous stage):

| Stage | Native (end-to-end) | Gold-upstream |
|---|---|---|
| Gold records | 116 | 116 |
| S1 identity/mention survival | 62 (53%) | 116 (100%) |
| S2 predicate ≥ 0.5 | 49 (79%) | 86 (74%) |
| S3 slot count ≥ multiplicity | 49 (100%) | 86 (100%) |
| S4 survives record cap | 49 (100%) | 86 (100%) |
| S5 all discrete fields and every role agree | 1 (2%) | 40 (47%) |
| S6 evidence agrees with a gold alternative | 1 (100%) | 22 (55%) |
| S7 exact record | **1 (0.9%)** | **22 (19%)** |

**Per-field agreement on matched predicted records:**
- Gold-upstream (n = 86): record kind 100%, directionality 100%, temporal state 95%, modality 93%, roles 92%, temporal scope 91%, polarity 86%, attribution 74%, evidence 48%.
- Native restricted to identity-exact records (n = 16): roles 81%, polarity 69%, attribution 13%, the rest 100%. Attribution is the weakest field here, but the denominator is tiny.

**Identity loss (native).** All 88 gold entity instances that failed to map to a predicted cluster had **no predicted mention at the gold span at all**. Identity clustering is therefore not the first failure; mention decision is. Candidate exposure is 100%: all 360 gold mention spans and all 120 gold evidence alternatives are in the decoder's enumerated sets (`K2_SEED101_CANDIDATE_EXPOSURE_PHASE0_R13_V01.json`). A gold span that is enumerated but not predicted was rejected by the span-type decision; the logits for those spans were not stored, so the cause is not verified beyond that.

**Calibration.**
- Tuple-predicate presence: gold-upstream AUC 0.995, Brier 0.004, ECE 0.003 over 11,472 pairs (108 positive). Native AUC 0.990, ECE 0.011.
- Emitted-record confidence (predicate probability) against exact records: gold-upstream AUC 0.48, ECE 0.68 (115 emitted, 22 exact). Native AUC 0.66, ECE 0.88 (143 emitted, 1 exact). **The predicate score measures tuple presence, not record correctness.**

**Count head.** Correct for every predicate-positive anchor: 78 of 78 gold-upstream, 41 of 41 native.

**Family pattern** (counts of the failing gold records by stage):
- B5: predicate below threshold for 16 of 24 records (gold-upstream); mention misses for 16 of 24 (native).
- B7: field/role failures for 14 of 16 (gold-upstream) and all 16 (native). Only 2 exact.
- B8: evidence failures for 8 of 16 (gold-upstream).
- B1: identity/mention misses for 14 of 16 (native).

**Resource cost.** 99 s for 64 documents across both modes. Median per-document latency 566 ms (native) and 552 ms (gold-upstream), p95 3.3 s and 1.6 s. Peak VRAM 58 MB. Full locks in `diagnostics/K2_PRETRAINED_seed101_subset16/PHASE0_DIAGNOSTIC_LOCK.json`.

## 5. Interpretation: contribution of each cause

| Cause | Finding | Share of loss |
|---|---|---|
| Measurement | v03 zeroed complete-document and singleton metrics by construction; corrected in v04 | Largest correction, not model loss |
| Candidate exposure | 100% of gold mentions and evidence enumerated | None in this subset |
| Mention decision (native) | 88 gold entities with no predicted mention; this is the first cap on end-to-end performance | Dominant end-to-end loss |
| Identity binding | Once mentions exist, identity-exact roles are 81–100% | Secondary |
| Relational discrimination | Kind and direction are perfect; roles 92%, polarity 86%, attribution 74%, predicate presence 74–79% | Moderate |
| Evidence selection | 48–55% of matched records | Largest conditional loss after the fields |
| Deterministic assembly | Exact given fields and evidence (100%) | None |

## 6. Limits

- 16 roots, one seed, 116 gold records. These are exploratory numbers with wide uncertainty, not a capability claim.
- Gold-upstream supplies gold identity, so its identity and mention stages are not independent measurements.
- Attribution and identity-exact denominators are small (16 in the native identity-exact subset).
- The v04 correction was made during this phase after the defect was found. It needs scientific review. Both v03 and v04 values are reported.
- Span-type logits for the 88 missed entities were not stored; the mention cause is inferred from absence, not measured at the logit level.
- Parameters, training-cost receipts and the full DEV family breakdown were not recompiled here.

## 7. Recommended next experimental intervention

The first intervention is a no-training **mention-decision audit**: store span-type logits and margins for the candidate spans, including the 88 missed gold spans, and test whether they are near the decision boundary, with any threshold change frozen before measurement. Mention survival caps the end-to-end pipeline, so this has the largest leverage per unit cost. Evidence selection and attribution are the next conditional losses, to be measured with oracle-anchored candidate ranking on cached features, still without training.

## 8. Not done here

- GENESIS G0 (Gate 4 V02 population) and OSG E0 (evidence invariance fixtures) are separate tickets in other trees and were not started in this session.
- No Library registration yet for these Phase 0 receipts (see the registration note in the reply).

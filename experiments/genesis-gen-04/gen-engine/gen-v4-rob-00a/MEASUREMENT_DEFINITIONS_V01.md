# ROB-00A · Frozen measurement definitions (V01)

**Frozen:** 2026-12-03, before any P2 (controlled) census row is collected.
**Scope:** definitions only. Implemented in `analysis/quotient_census.py` (`key_of`, `census_level`, `loo_accuracy`, `first_failing_boundary`) and in `gen-engine-scale-w1/src/bin/rob00a_census.rs`.
**Disclosure on S01 (development corpus):** the S01 census rows were collected before this file existed, using the same key and ceiling definitions. Two descriptive fields (`majority_baseline_grade`, `relevant_in_conflicting_class`) and the leave-one-out ceiling (`loo_class_accuracy`) were added to the analysis script after the S01 in-sample ceiling had been viewed. No threshold, population or label was changed. The S01 numbers are re-derived from the final script and reported with that provenance.

## 1. Items and labels

- **Item:** one (query, passage) pair inside a world. Passage id = index within its world. Query id is globally unique.
- **Gold grade:** integer 0–3, from the judgments file. S01: human judgments (annotator_1, annotator_2, consensus, adjudicated_overlap). P2: assigned by the template at construction (`provenance = construction_template`).
- **Relevant:** grade > 0.
- **Relation tag:** construction or judgment label (e.g. `identity_swap`, `role_reversal`). Used only for descriptive profiles, never in any key.

## 2. Observation levels (as realised by the harness)

The pre-registered ladder (V0–V5) is realised only as far as the W1-H engine exports. See `D1_OBSERVATION_CONTRACT_V01.md`.

| Level | Fields in key | Realised as |
|---|---|---|
| V0 | `query_tokens`, `group_count`, `touched`, `coverage_bits` (if touched) | exported |
| V1 | V0 + `scored`, `tier`, `score_bits`, `strength_bits`, `inventory_rank`, `in_menu`, `selected`, `delivered` | exported |
| V1+S | V1 + `source_type` | **not** V4. `source_type` is a corpus label, not an engine observation. Reported as "V4 (as realised)". |
| V2, V3, V5 | — | not exported; not measured |

Missing observations are the literal `NA` and are never coerced to zero. A key that contains `NA` is still a key (NA is a value), and this is stated in each report.

## 3. Equivalence and collision

- **Observation-equivalence class:** items with identical key at a level. Keys exclude query ids, passage ids, document ids and world ids (identifier-independence is tested by control C-ID, §7).
- **Conflicting-label collision:** a class containing two or more distinct gold grades.
- **Conflicting-collision mass:** items in conflicting classes divided by all items.
- **Singleton mass / nontrivial collision mass:** share of items in size-1 classes / size-≥2 classes.

## 4. Ceilings (both reported; the leave-one-out value is the headline)

- **In-sample ceiling:** sum over classes of the count of the modal grade, divided by n. Optimistic: every singleton scores 1.
- **Leave-one-out (LOO) class accuracy (headline):** each item is predicted by the modal grade of the other members of its class; ties go to the lower grade; an item with no other member is predicted with the global modal grade. Fraction correct.
- **Majority baseline:** fraction of items with the global modal grade (0 on S01 and P2).
- **Gain over majority:** LOO accuracy minus majority baseline (and in-sample ceiling minus majority baseline). A value ≤ 0 means no information beyond predicting the majority grade.

## 5. Relevant-pair descriptors

- Relevant pairs in a conflicting class; relevant pairs in a singleton class; per-relation-tag counts.

## 6. Counterfactual pairs and first failing boundary

- **First failing boundary (relevant pairs only):** not touched → `not_accessible_lexically`; touched but not scored → `touched_not_scored`; scored but not in menu → `scored_not_in_menu`; in menu not selected → `in_menu_not_selected`; selected but not delivered → `selected_lost_at_packing`; delivered → `delivered`.
- Ledger rows (D4) record, per P2 pair: family, relation tag, grade, the class identifier at each level, and the boundary.

## 7. Defect controls (the calibration criterion)

A control is **detected** if the stated test below passes. A family is **uncalibrated** if any control assigned to it is not detected; conclusions for an uncalibrated family are withheld.

| Control | Test | Detected when |
|---|---|---|
| C-ID arbitrary identifier substitution | rename all query and document identifiers; recompute the class partition at V0/V1/V1+S | partition identical (no class splits) |
| C-SHORT irrelevant unique-feature injection | append a unique non-semantic token to each passage; recompute | in-sample ceiling rises AND LOO gain does not exceed the unmodified LOO gain |
| C-DEST correspondence destruction | permute gold grades (with their tags) across the pairs of each world | LOO gain falls to ≤ 0 |
| C-ROLE role reversal | verify the construction labels of directionality pairs | every role-reversed pair has a grade different from its original |
| C-NEG negation-scope shift | verify the construction labels of polarity pairs | every negated pair has a grade different from its affirmative original |
| C-CONJ cross-entity conjunction | verify the construction labels of conjunction pairs | cross-entity conjunct pair has grade < 3 on the joint query |
| C-NS namespace collision | verify identity-swap pairs carry differing grades | every identity swap has differing grades on the two entity queries |
| C-PREM withheld premise | requires V5 sufficiency oracle | **not implementable; reported uncalibrated for every family that depends on source sufficiency** |

C-ROLE, C-NEG, C-CONJ and C-NS test the label path only (they show the construction assigned the intended meaning change). They do not test whether retrieval separates them. That separation is the subject of the census, not of the control.

## 8. Verification gates (before any result is reported)

- **Parity:** `rob00a_census parity` must report 0 mismatches on the same worlds. Non-zero parity voids the run.
- **Golden:** the 7,120-check verifier must pass unchanged (run record in the findings).
- **Diff scope:** the only engine-side changes are read-only accessors listed in D1.

## 9. Decision reporting

Hypothesis outcomes are reported as descriptive values with their population and control status. No threshold decides a verdict. Where a pre-registered threshold was `[PROPOSED]`, the value is reported as a number and the threshold is marked **not applied (owner directive, 2026-12-03)**.

## 10. Inter-annotator reliability

Each S01 judged pair carries one judgment record (no duplicate pairs). Inter-annotator agreement is therefore **not measurable** from this file and is reported as unavailable.

# G0 Tier-2 budget investigation: protocol v02 (preparation)

**Status.** Exploratory investigation. Preparation under OWNER:GO (2026-11-30) with decisions D1 to D6 as recorded in section 13. Scored execution is separately authorized and is not authorized by this document. Nothing here is a qualification, a promotion or a claim of non-inferiority.

**Lineage.** Supersedes `G0_TIER2_BUDGET_TEST_PREREG_DRAFT_V01.md` for preparation. That draft is kept unchanged. Motivated by `results/G0_ADMISSION_FINDINGS_R23.md`. The R23 population is used for design and as an exposed reference only. Fresh decisions must not use R23 outcomes, qrels or question sets.

---

## 1. Question

Does the bounded Tier-2 backfill of GEN-ACQ v02 buy enough delivered strong evidence to justify the non-relevant documents it delivers, and if so at what total pool cap? The investigation reports the trade-off. It does not adopt an arm.

## 2. Arms

Only the Tier-2 total pool cap differs between arms. Everything else is frozen.

| Arm | Label | Tier-2 `slot_cap` | Construction |
|---|---|---:|---|
| A | GEN-ACQ-v02-T2off | 0 | `gen_acq_v02_t2off()`: `TIER2_V02` with `slot_cap = Some(0)` |
| B | GEN-ACQ-v02 (frozen control) | 10 | `gen_acq_v02()`, unchanged |
| C | GEN-ACQ-v02-T2K24 | 24 | `gen_acq_v02_t2k24()`: `slot_cap = Some(24)` |

Frozen for all arms: VisibleOnly visible-IDF coverage, Tier-1 floor 0.20 and exponent 2.0, whole-identifier transport (`COMPOUND_V02`), the stem policy, backfill df gate θ = 0.25, backfill visible-coverage gate 0.08, pool-key order, λ-weighted menu selection, candidate limit 150, menu depth 24.

**Common delivery budget.** 24 items, 32,768 bytes, 1,500 tokens (`passage_tokens_count`, title plus text).

**Arm isolation.** A config-diff receipt is required before any run. It must show that the three configurations differ only in `slot_cap` and `label`. The diff is produced by `src/bin/g0_t2_arm_config_diff.rs`.

**Trigger.** Backfill runs when K1 < min(slot cap, K_target), with K_target = min(150, max(24, 24)) = 24. Arm A never backfills. Arm C backfills for every query with K1 < 24.

## 3. Source boundary (D1)

**Authorized class.** Ordinary open-Library research reports, protocols and technical notes: `.md` files directly inside top-level experiment folders.

**Excluded, always:**
- every folder that supplied an R23 corpus file (the exposed development families). This is computed from the R23 selection manifest;
- the S01 origin folders and `neon-standalone`;
- `genesis-gen-*` and `gate4`. The original Gate 4 is not opened by any step;
- any path or paragraph containing a protected or sealed token, a custody term or a credential-like pattern;
- any paragraph whose normalized hash matches exposed material: S01, GEN-00 and GEN-04 developmental inputs, and the R23 excerpt corpus.

**Excerpts.** Paragraphs of 150 to 700 characters with at least one run of four letters. Within each file, excerpts are ranked by a seeded hash and deduplicated. Any excerpt that duplicates another selected excerpt is rejected.

**Selection.** Deterministic from a committed seed. Target 50 files, four excerpts each, at most two files per folder. The stage-0 freeze commits the seed hash, the script hash and the protocol hash before any candidate is read.

**Recorded.** The exact selected manifest, the per-reason exclusion counts, and every verification check, including the author-view check. The receipt includes the seed as revealed.

## 4. Corpus and views

- Target corpus: 200 excerpts from 50 files. Identifiers `G0T2-DOC-001` to `G0T2-DOC-200`.
- The internal corpus carries `origin_path` (audit metadata for the developer).
- The **author and annotator view** carries only `doc_id`, `title`, `text` and `text_sha256`. Authors and annotators must not receive `origin_path`. Any system given the corpus receives the same view.
- Question authors and annotators do not read origin documents or any `results` folder.

## 5. Questions (D5)

- **Target.** 60 questions over the 200-excerpt corpus.
- **Focus.** Naturally occurring acquisition difficulty: low lexical overlap, partial coverage of a multi-part query, identifier or notation variants, and ordinary controls with clear lexical overlap.
- **No category quotas.** The old Gate 4 category allocation is not imposed. The realized distribution is recorded, not enforced.
- **Observability labels.** `lexically_observable` (control), `low_overlap` (partial or sparse lexical coverage), `notation_variant`, `multi_component` (multipart, with `required_components`), `ambiguous` (with `intended_reading`), `corpus_absent` (with `absence_reason`).
- **Authoring rules.** Questions must be answerable from the author view unless labelled `corpus_absent`. Do not quote an excerpt verbatim. Do not fabricate relationships, identifier collisions or dependencies.
- **Independence.** Authors do not design or see the arms, retrieval outputs, judgments or run logs.

## 6. Judging (D6)

- **Grades.** 0 non-relevant, 1 contextual, 2 or 3 strong. Grades follow the S01 rubric for the requested operation, with a relation tag per pair. No credit for bare lexical overlap.
- **Coverage.** Exhaustive: 60 × 200 = 12,000 question-excerpt pairs.
- **Annotation.** Two independent AI annotation sessions, each blind to the other and to system outputs. Unresolved grades are allowed and are not treated as negative evidence.
- **Adjudication.** A separate AI adjudicator resolves mechanically listed disagreements against the rubric and excerpt text. No averaging and no default to either annotator.
- **Labels.** All judgments are AI-only. Nothing is described as human-adjudicated.

## 7. Relevance definitions (D2)

- **Grade 0** is non-relevant. Grade 1 is contextual. Grade 2 or 3 is strong relevance.
- **Grade 0 is not an exact semantic equivalent of the S01 `unrelated` tag.** Results that use grade 0 must say so.
- Unresolved pairs are excluded from rankings and reported separately.

## 8. Metrics

**Primary.** Delivered strong recall: per question, strong documents delivered divided by strong documents judged, over questions with at least one strong document. Corpus-absent questions are excluded.

**Top-10 comparison.** This is stricter and is reported with its context. For each arm and question:
- occupied top-10 slots;
- non-relevant (grade 0) count among those slots;
- precision over occupied slots, counting grades ≥ 1 as relevant;
- strong count in the top ten.

**Delivered evidence completeness.** For `multi_component` questions: the share of required components with at least one delivered witness. For other questions: delivered strong recall, as in §8 primary.

**Secondary.**
- contextual delivered recall (grade ≥ 1);
- nDCG@10 with R2.3 gains;
- delivered non-relevant documents per question (grade 0);
- delivered items and bytes;
- Tier-2 admissions, strong and grade 0, from the admission ledger.

**Diagnostic.** The first-losing-stage table, produced by the G0 ledger and classifier with a version bump.

**Resource.** Touched documents, scored pool size, menu size, delivered count and bytes. Latency is single-host and descriptive only. Tokens are not exported, so bytes are a proxy.

## 9. Engineering tolerances (D3)

These are engineering tolerances. They are not guarantees of statistical power.

- **A versus B, recall.** Absolute recall-loss tolerance of **0.02**, retained from the owner's rule. Non-inferiority is claimed only if the one-sided 95 % upper bound on the loss (B − A) is below 0.02. Otherwise the result is reported as not established.
- **C versus B, cost.** Provisional tolerance: at most **one additional delivered grade-0 document per query on average** relative to B.
- **Top-10 comparison.** Preserved in its stricter form. Reported for A versus B and C versus B. For C, the top-10 grade-0 count must not increase on the point estimate.

## 10. Contrasts and statistics (pre-declared)

Two confirmatory contrasts:
- **K1 = A − B**: removing Tier-2.
- **K2 = C − B**: the budget-matched cap.

Each is evaluated on five quantities: primary recall, top-10 grade-0 count, evidence completeness, delivered grade-0 per query, and nDCG@10.

Method: paired bootstrap over questions, 10,000 resamples, seed fixed in the frozen scoring script. Source-group sensitivity: leave one source folder group out at a time, as in R2.3 §9. Report the number of questions whose top-10 menu differs between B and C, and between B and A.

Each arm is run twice, and menus and deliveries must match exactly.

## 11. Dispositions (replacing automatic adoption)

Every arm is **preserved** in the record, whatever the outcome. Each investigation ends with one of three dispositions:

- **Preserve.** Keep the arm's record and configuration as measured. No claim of superiority.
- **Prefer for further development.** Exploratory only. Assigned only when the criteria below are met.
- **Unresolved.** Criteria not met, not established, or mixed.

Criteria:
- **Prefer A (Tier-1 only) for further development** if the top-10 grade-0 reduction versus B has a CI excluding zero in the favourable direction, **and** non-inferiority on recall is established under §9.
- **Prefer C for further development** if the recall gain versus B has a CI excluding zero, **and** the added delivered grade-0 documents per query are at most 1.0, **and** the top-10 grade-0 point estimate does not increase.
- **Preserve B** if neither A nor C is preferred. B is not claimed superior.
- **Unresolved** if a top-10 advantage of A holds but recall non-inferiority is not established, or if the outcomes are mixed.

No non-inferiority claim is made when an interval cannot establish it.

## 12. Integrity and boundaries

- Arms, scoring script, contrasts and dispositions are frozen before any output is read. Each carries a hash.
- Raw runs are new files. Failed or invalid attempts are preserved with receipts. Nothing is overwritten.
- A change to any rule after outputs are read makes the attempt exploratory and removes it from the confirmatory set.
- The R23 rarity-first Tier-2 order, checked post hoc and rejected, is not reintroduced as an arm.
- No protected, sealed, custody or credential material. The original `gate4/` folder is not opened. No production change. No custody action. No promotion. Library registration records evidence only.

## 13. Owner decisions recorded (OWNER:GO)

- **D1.** Authorized: fresh ordinary open-Library research reports, protocols and technical notes, under the R2.3 source protections. Exclusions as in §3. The exact selected manifest and exclusion checks are recorded. No original Gate 4 access.
- **D2.** Grade 0 non-relevant, grade 1 contextual, grade ≥ 2 strong. No claim of exact equivalence to the S01 `unrelated` tag. Top-10 non-relevant counts are reported with occupied slots, precision, recall and delivered evidence completeness.
- **D3.** Recall-loss tolerance 0.02 retained. C provisional tolerance: at most one additional delivered grade-0 document per query on average versus B. Stricter top-10 comparison preserved. Engineering tolerances only.
- **D4.** All three arms: A cap 0, B frozen cap 10, C cap 24. No additional cap sweep and no rarity-order variant.
- **D5.** 200 excerpts and 60 questions retained. Focus on naturally occurring acquisition difficulties, partial lexical coverage and ordinary controls. No old Gate 4 category quotas.
- **D6.** AI-only independent annotation and adjudication. Reported as exploratory.

## 14. Freeze sequence

1. Stage-0 freeze: protocol, script and seed commitment hashes.
2. Selection run, with the source manifest, exclusion counts and verification checks.
3. Arm config-diff receipt.
4. Question authoring by independent authors, then question freeze with SHA-256.
5. Two independent annotation sessions, then adjudication, unresolved list and judgment freeze.
6. Scoring script and contrasts frozen with hash.
7. Freeze receipt returned to the owner.
8. Scored execution, separately authorized.

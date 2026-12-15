# G0 Tier-2 budget test: pre-registration DRAFT v01

**Status: DRAFT. Not frozen. Not authorized for execution. Not registered in the Library.**
Owner decisions D1 to D6 in section 11 are open. Nothing here may be run, scored or reported as a result until those are made and the freeze sequence in section 10 is complete.

Lineage: designed from `results/G0_ADMISSION_FINDINGS_R23.md`. The R23 population is used for design only. Fresh decisions must not use R23 outcomes, qrels or question sets.

---

## 1. Question

Does the bounded Tier-2 backfill of GEN-ACQ v02 buy enough strong recall to justify the non-relevant documents it admits? If it does, what total pool cap should it use?

R23 gives the motivation. Backfill admitted 180 pairs, of which 2 were strong (1.1 %) and 156 were non-relevant. It recovered 2 strong pairs for those admissions.

## 2. Arms

Only the Tier-2 total pool cap differs between arms. Everything else is frozen.

| Arm | Label | Tier-2 `slot_cap` | Engine effect |
|---|---|---:|---|
| A | GEN-ACQ-v02-T2off | 0 | `bound = min(0, K_target) = 0`, so `k1 < bound` never holds and backfill never runs |
| B | GEN-ACQ-v02 (frozen control) | 10 | Unchanged `AcqV01Config::gen_acq_v02()` |
| C | GEN-ACQ-v02-T2K24 | 24 | `bound = min(24, K_target) = 24`, so the cap equals the delivery budget |

Feasibility was checked in `src/direct_runtime.rs` (`bound = t2.slot_cap.map_or(k_target, |cap| cap.min(k_target))`) and `src/acq_v01.rs` (`validate()` does not reject `Some(0)`).

Frozen for all arms:
- VisibleOnly visible-IDF coverage, with Tier-1 floor 0.20 and exponent 2.
- Whole-identifier transport (`COMPOUND_V02`) and the stem policy.
- Backfill gates: df/N ≤ 0.25 and visible coverage ≥ 0.08.
- Pool-key order, and the λ-weighted menu selection.
- Candidate limit 150, menu depth 24.
- Delivery budget 24 items, 32,768 bytes, 1,500 tokens (`passage_tokens_count`).

Before any run, a config-diff receipt must show that the arms differ only in `slot_cap` and `label`.

Arm C is the budget-matched arm. With cap 24, the trigger fires for every query with K1 < 24, so more queries backfill than in B.

## 3. Population

- **Corpus.** Fresh open-Library excerpts that the owner has authorized (D1). Disjoint from the R23 corpus, with no R23 document IDs reused. Excluded: all S01 origin directories, GENESIS-GEN and NEON development folders, and all protected, sealed, custody and credential material. Use the same exclusion rules as the Gate 4 preparation.
- **Size.** Target 200 excerpts from about 50 files. Target 60 questions with the R2.3 allocation: answerable 14 (at least 6 low-overlap), directional 10, identifier cross-notation 8, complementary 12, ambiguous 8, corpus-absent 8.
- **Authoring.** Authors are independent of the engine developer. They receive the derived view described in R2.3 section 4, with `origin_path` and `revision_family` removed. They do not consult full origin documents.
- **Annotation.** Two blind, exhaustive annotation sessions over 60 × 200 = 12,000 pairs, with a separate adjudicator. Unresolved pairs are kept as a list and are not treated as negative.
- **Freeze.** Corpus, questions, judgments, unresolved list, component definitions and arm configs are each hashed, and one freeze receipt records them.

## 4. Metrics

**Primary.** Delivered strong recall, `deliv_recall_strong`, as defined in R2.3. Strong means grade ≥ 2. Corpus-absent questions are excluded from recall.

**Secondary, reported in this order:**

- **S1, top-10 non-relevant count.** The number of grade-0 documents among the first 10 menu entries, summed over questions. S01 used the `unrelated` relation tag, so mapping that criterion to graded relevance is decision D2.
- **S2, contextual delivered recall.** Grade ≥ 1.
- **S3, nDCG@10.** Gains as in R2.3.
- **S4, delivered cost.** Non-relevant documents delivered per question, and delivered bytes.
- **S5, Tier-2 yield.** Strong and non-relevant Tier-2 admissions per arm, from the admission ledger.

**Diagnostic.** The first-losing-stage table per arm, produced by the G0 ledger and classifier (`G0_ADMISSION_ANALYSIS_R23.py`) with a version bump.

**Resource.** Touched documents, pool size, menu size, delivered count, bytes, and descriptive latency. Tokens are not exported, so byte totals are a proxy. Latency is descriptive and single-host.

## 5. Pre-declared contrasts

Only these are confirmatory:

- **K1 = A − B**, the cost of removing Tier-2.
- **K2 = C − B**, the effect of the budget-matched cap.

Each is evaluated on the primary endpoint and on S1.

Method: paired bootstrap over questions, 10,000 resamples, seed fixed in the frozen scoring script. Include source-group sensitivity, dropping one source family at a time (R2.3 section 9).

Checks:
- Each arm runs twice, and menus and deliveries must match exactly.
- Report the share of questions whose top-10 menu changes between B and C, and between B and A. This measures the λ-menu interaction, which means top-10 invariance cannot be assumed.

## 6. Power: what this test can and cannot resolve

On R23, Tier-2 contributed 2 strong pairs in total. A fresh population of about 100 strong pairs will probably resolve large top-10 differences, since R23 Tier-2 admitted 156 non-relevant pairs. It will probably not resolve recall differences of a few percentage points.

Consequence: a non-inferiority conclusion on recall needs a margin (D3) and a sample sized to resolve it. Sample size has not been computed. Doing so from R23 per-question structure is recommended before freezing (D5). Until then, treat recall results as descriptive unless the sample is sized for them.

## 7. Decision rule (fixed before the run)

Proposed defaults are in brackets. The owner sets the final values (D2 and D3).

- **Adopt A (Tier-1 only, precision-first)** if K1's top-10 non-relevant reduction has a CI excluding zero in the favourable direction, and K1's strong-recall loss has an upper CI bound below [0.02].
- **Keep B** if A fails the recall margin and K2 shows no recall gain with a CI excluding zero.
- **Adopt C** only if K2's strong-recall gain has a CI excluding zero and K2's top-10 non-relevant count does not rise [by more than 0]. Also report K2's rise in delivered non-relevant documents per question against the limit set in D3.
- **Otherwise: no decision.** Report descriptively. Do not re-tune.

Context for D3 and D4 (descriptive, from R23 and S01; not predictions):
- On R23, A keeps the Tier-1 pool at about 8 per query and loses the 2 Tier-2 strong pairs.
- In S01, the VisibleOnly arm without backfill had 97 unrelated-tag top-10 entries, against 272 for v02. Its recall@10 was 0.607, against 0.705 for v02 and a target of ≥ 0.70. This is a precedent, not the same arm: it lacked the transport change. It does show the tension directly. A is likely to meet the precision criterion and miss the recall criterion.
- On R23, going from cap 10 to cap 24 adds 3 strong pairs and 709 non-relevant admissions, about 236 non-relevant per strong pair.

## 8. Integrity rules

- Arms, scoring script, contrasts and decision rule are frozen before any output is read. A hash is recorded for each.
- Raw runs are written as new files. Failed or invalid attempts are preserved with receipts. Nothing is overwritten.
- Changing a rule after reading outputs makes the attempt exploratory and removes it from the confirmatory set.
- The R23 rarity-first Tier-2 order was checked post hoc, admitted 0 strong pairs at cap 10, and is rejected. It must not be reintroduced as an arm.
- Labels stay honest. Annotation is AI-only unless D6 adds a human subset. Results are reported as exploratory unless adjudicated by a human.
- No protected, sealed or custody material. The original `gate4/` folder is not opened. No production change, no custody action, no promotion.

## 9. Pre-run checklist

1. Owner authorization of the fresh source boundary, naming folders and files (D1).
2. Corpus build with hashes and an exclusion-check receipt.
3. Independent question authoring, then question freeze with SHA-256.
4. Two blind exhaustive annotations, then adjudication, unresolved list and judgment freeze.
5. Arm config-diff receipt: only `slot_cap` and `label` differ.
6. Scoring script and contrasts frozen, with hash.
7. Owner run authorization naming the arms and the decision rule.

## 10. Freeze sequence

Freeze receipt, then owner authorization, then one run. The run writes raw outputs and a scores file as new files, with hashes. Results are reported under the decision rule above, including any failed attempt.

## 11. Open owner decisions

- **D1.** Fresh source boundary: which folders and files are authorized as open-Library material.
- **D2.** Mapping of the S01 top-10 `unrelated` criterion to graded relevance on Gate 4, and its threshold.
- **D3.** Recall non-inferiority margin [0.02 proposed], and the acceptable rise in delivered non-relevant documents for arm C.
- **D4.** Whether arm C is included. It is the budget-matched arm and costs about 236 non-relevant admissions per extra strong pair on R23.
- **D5.** Sample size. Use 60 questions as drafted, or a larger sample sized for the recall endpoint.
- **D6.** Whether a human-adjudicated subset is required, or the test stays AI-only and exploratory.

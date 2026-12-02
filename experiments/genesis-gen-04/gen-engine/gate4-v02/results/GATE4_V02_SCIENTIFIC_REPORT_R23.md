# Gate 4 V02 — scored evaluation report (protocol R2.3)

**Authorization:** OWNER:GO, scored execution under protocol `33400192…` and freeze receipt `219b9236…`.
**Status:** scored execution complete for all nine frozen profiles. Descriptive results only; no tuning, no new composition, no coefficient change. Original Gate 4 (`gate4/`) remains unopened.

## 1. What was run

- Corpus: 200 excerpts from 50 files (`f8f5d5da…`). Questions: 60 (freeze v02, `5afc86c1…`). Final categories: answerable 18 (of which 4 are the explicit-negative reclassifications Q25, Q26, Q51, Q54), directional 10, identifier 8, complementary 12, ambiguous 8, corpus-absent 4.
- Judgments: 11,999 resolved pairs, 1 unresolved pair (Q22 / DOC-057) removed from rankings before scoring.
- Budgets: 24 items, 32,768 bytes, 1,500 tokens (`passage_tokens_count`). Engine arms use their physical packers under these numbers; FTS5 and the QPS reference use a ranked-prefix packer with the same budgets.
- Profiles: SQLite FTS5; Canonical Phoenix QPS V2.01 (`phoenix_lexical_qps`, as in the registered S01 bench); GEN (frozen); GEN-ACQ v02; V3-0; V3-A; V3-AB; E3b ADD-MEAN (μ = 0.25945169846921545, cast to f32 as in the registered harness); V3-ABC-RN.
- Identity check: every engine profile was run twice; menus and deliveries matched exactly on all 60 questions (0 mismatches).
- Runner: `src/bin/gate4_v02_run.rs` (no engine source changed). Scoring: `GATE4_V02_SCORE_R23.py`.

## 2. Native capacity refusal (preserved)

Question **Q43** (complementary, multipart) exceeds the engine's native 32-group query limit (`MAX_QUERY_GROUPS = 32`). All seven engine profiles (GEN, GEN-ACQ v02, V3-0, V3-A, V3-AB, E3b, V3-ABC-RN) refused it and deliver nothing. The reference profiles (FTS5, QPS) answered it. The refusal is scored as zero delivery, and a sensitivity analysis excludes Q43. The limit was not worked around.

## 3. Results (delivered strong recall, mean over questions; strong = grade ≥ 2)

| Profile | Answerable (18) | Directional (10) | Identifier (8) | Complementary (12) | Ambiguous (8) |
|---|---:|---:|---:|---:|---:|
| SQLite FTS5 | 0.944 | 0.980 | 1.000 | 0.983 | 0.969 |
| Canonical QPS V2.01 | 0.935 | 0.960 | 1.000 | 0.944 | 0.969 |
| GEN | 0.917 | 0.960 | 1.000 | 0.861 | 0.969 |
| GEN-ACQ v02 | 0.796 | 0.980 | 1.000 | 0.889 | 0.969 |
| V3-0 | 0.796 | 0.980 | 1.000 | 0.847 | 0.969 |
| V3-A | 0.889 | 0.980 | 1.000 | 0.847 | 0.969 |
| V3-AB | 0.889 | 1.000 | 1.000 | 0.847 | 0.969 |
| E3b ADD-MEAN | 0.889 | 1.000 | 1.000 | 0.847 | 0.969 |
| V3-ABC-RN | 0.870 | 0.930 | 1.000 | 0.831 | 0.938 |

Component coverage on complementary questions (delivered): FTS5 1.000, QPS 0.958, GEN-ACQ v02 0.917, GEN and E3b 0.875, V3-0, V3-A, V3-AB and V3-ABC-RN 0.875.

Median p95 latency (single host, descriptive only; not a portable benchmark): FTS5 2,950 µs; QPS 1,097 µs; GEN 249 µs; V3-ABC-RN 175 µs; E3b 133 µs; V3-AB 133 µs; GEN-ACQ v02 106 µs; V3-A 106 µs; V3-0 110 µs.

## 4. Paired contrasts (primary metric: delivered recall strong; bootstrap 10,000 resamples over questions)

| Contrast | n | Mean difference | 95% CI | W/L |
|---|---:|---:|---|---|
| C1 structural depth, V3-AB − V3-A (complementary) | 12 | 0.000 | [0.000, 0.000] | 0/0 |
| C2 frontier, V3-AB − GEN-ACQ v02 (all) | 56 | +0.024 | [−0.014, +0.070] | 4/1 |
| C3 accessibility, V3-A − V3-0 (low-overlap answerable) | 6 | +0.222 | [0.000, +0.556] | 2/0 |
| C4 additive, E3b − V3-AB (ambiguous) | 8 | 0.000 | [0.000, 0.000] | 0/0 |
| C5 compression, V3-ABC-RN − V3-AB (complementary) | 12 | −0.017 | [−0.050, 0.000] | 0/1 |
| C6 composite, GEN − QPS (all) | 56 | −0.024 | [−0.065, 0.000] | 0/2 |
| C7 composite, GEN-ACQ v02 − QPS (all) | 56 | −0.053 | [−0.121, +0.003] | 2/4 |

Excluding Q43 (refused questions) leaves every conclusion unchanged: C2 +0.025 [−0.015, +0.073]; C6 −0.006 [−0.018, 0.000]; C7 −0.036 [−0.096, +0.011].

Contrasts on nDCG@10 are in `GATE4_V02_SCORES_R23.json`. Nothing excludes zero in favour of the engine family on the primary metric. C3 has a positive point estimate on six questions, and its lower bound touches zero.

## 5. Where the engine family lost relevant documents

For strong-relevance documents that were not delivered, the first observable boundary (protocol §8, observable sets only) was:

- **Posting visibility** (document never touched by any query term): 4 documents, the same for every engine profile.
- **Eligibility or acquisition capacity** (touched but not admitted): 5–10 per profile; the two are not separable with the instrumentation available, so they are reported together.
- **Structural depth, adaptive selection, ranking/menu, physical packing:** small counts, mainly V3-ABC-RN (adaptive selection, 6).
- **FTS5 and QPS:** boundaries **unobservable** (no internal stage exposure).

So the engine family's losses sit at the acquisition boundary, not at delivery or packing. This is the empirical atlas the protocol asks for; it does not rank systems.

## 6. Interpretation

- On this corpus and question set, the lexical baselines (FTS5 and QPS) match or exceed every structural profile on the primary metric, most visibly on complementary questions. The structural family does not show a delivery advantage that survives paired bootstrap.
- The clearest within-family signal is C3 (accessibility), which is positive but rests on six questions and has a CI that touches zero.
- Structural-depth (C1) and additive (C4) contrasts are exactly zero on every question: the mechanisms did not change any delivered set on these questions.
- The composites are architectural, not operator effects. GEN and GEN-ACQ v02 each bundle many differences from QPS, so they cannot be attributed to any single operator.

## 7. Caveats

1. **AI annotation and adjudication only.** Two same-family model sessions per pair (agreement 11,913 of 12,000 before adjudication) and AI adjudicators. None of this is human-adjudicated.
2. **Corpus is not a random sample of the Library.** Results describe transfer to this corpus. Excerpts from the same file are dependent; the bootstrap is over questions and does not account for source-file dependence beyond that.
3. **Reclassified questions.** Q25, Q26, Q51 and Q54 are answerable only by an explicit statement that the measurement was not performed. Their relevant documents are refutations, not measurements. They are reported with the descriptive tag `explicit_negative_knowledge`; the explicit-negative subset mean delivered recall is 1.000 for FTS5 and QPS and 0.750 for the engine family, on four questions.
4. **Corpus-absent questions (Q24, Q27, Q52, Q53)** have no relevant document and do not enter recall or nDCG.
5. **Neural residual atlas.** The owner's authorization names a "neural residual atlas". No neural component is defined in the frozen protocol (R2.3 section 12 excludes neural intervention), so no neural residual atlas was produced. The diagnostic output is the protocol's boundary atlas (section 5 above).
6. **Refusal.** One native capacity refusal (Q43) is a result about the engine, not a sampling artefact, and is kept in the primary analysis.
7. **Latency** was measured on one host and is not used in any conclusion.
8. **Canonical QPS.** Mapped to the `phoenix_lexical_qps` reference used by the registered S01 bench; any other definition would need the owner to name it.

## 8. Files

- Raw run: `results/GATE4_V02_RUN_R23_RAW.json`
- Scores and contrasts: `results/GATE4_V02_SCORES_R23.json`
- Runner: `src/bin/gate4_v02_run.rs`; scorer: `GATE4_V02_SCORE_R23.py`
- Freeze receipt: `GATE4_V02_FREEZE_RECEIPT_R23.json`

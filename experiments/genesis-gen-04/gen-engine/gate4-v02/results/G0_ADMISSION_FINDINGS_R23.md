# G0 — Admission losses on the exposed Gate 4 V02 population (R23)

**Status: DISCOVERY ONLY.** Descriptive diagnostic of the R23 scored population. Not scoring, not qualification, not promotion. No threshold, weight or cap was changed, and no new retrieval was evaluated. Labels: AI-only annotation and adjudication, single operator, exploratory. The original Gate 4 (`gate4/`) was not opened.

Protocol and population: R2.3, freeze receipt `GATE4_V02_FREEZE_RECEIPT_R23.json`, 200 excerpts / 50 files, 60 questions. Q43 is refused by every engine profile (`QueryTooLarge`, 33 tokens against `MAX_QUERY_GROUPS = 32`), so the engine analysis covers 59 questions and 101 strong pairs (grade ≥ 2). Contextual pairs (grade 1) are reported separately.

## 1. Where strong-relevance documents are lost (first losing stage)

| Stage (first point of loss, in order) | GEN (frozen) | GEN-ACQ v02 |
|---|---:|---:|
| S0 posting visibility (never touched) | 0 | 0 |
| S1 Tier-1 coverage floor (cov < 0.20), no backfill | 7 | 0 |
| S1a floor missed, backfill not triggered (pool already ≥ 10) | – | 0 |
| S1b Tier-2 document-frequency gate (rarest matched winner df/N > 0.25) | – | 2 |
| S1c Tier-2 visible-coverage quality gate (cov < 0.08) | – | 1 |
| S1d Tier-2 slot cap (10 − K1 slots, all eligible pairs ranked by impact × cov²) | – | 6 |
| S2 menu not selected | 2 | 0 |
| S3 packing budget | 0 | 0 |
| **Delivered** | **92** | **92** |

Both profiles deliver 92 of 101 strong pairs. The losses differ in location, and the stages that cost the most pool are different: GEN drops strong pairs at the floor, v02 drops them at the backfill stage.

Per stratum (final classification), v02 vs GEN: answerable 6 lost vs 4 (v02: 1 df gate, 5 slot cap); complementary 1 vs 2; directional 1 vs 2; ambiguous 1 vs 1; identifier cross-notation 0 vs 0.

## 2. What the IDF-visible Tier-1 rule does to the pool (GEN-ACQ v02 versus GEN)

Pairs that are Tier-1 under uniform coverage but not under visible-IDF coverage (v02's whole-identifier grouping held fixed, from the same engine's own coverage values). "Transport" in the tables below means the change from GEN's groups and fragment credit to v02's whole-identifier concept groups, which changes both the group count and the per-group credit:

| Quantity | GEN | GEN-ACQ v02 |
|---|---:|---:|
| Tier-1 pool per query (mean) | 62.0 | 8.2 |
| Tier-1 pool, non-relevant entries (total over 59 queries) | 3,374 | 270 |
| Tier-1 pool, strong entries (total) | 94 | 90 |
| Tier-1 demotions among strong pairs, weighting | – | 5 (3 lost, 2 recovered by backfill) |
| Tier-1 demotions among non-relevant + contextual pairs, weighting | – | 3,580 |

Reading: the visible-IDF floor is a precision filter. It removes 3,580 non-relevant or contextual pairs from Tier-1 to cost 5 strong pairs (0.14 % of the demoted pairs). Strong share of the Tier-1 pool rises from 2.6 % to 18.6 %.

## 3. Tier-2 backfill: where the remaining losses sit

- Backfill is triggered for 43 of 59 queries (K1 < 10). Backfill-eligible pairs (below the floor, df gate and quality gate passed) number 2,785 across all 59 questions, of which **8 strong**, 88 contextual and 2,689 non-relevant. In the 43 triggered queries there are 2,086 eligible pairs: 180 admitted and 1,906 slot-capped.
- Admitted Tier-2: 180 pairs, of which **2 strong** (1.1 %), 22 contextual, 156 non-relevant.
- Strong eligible pairs lost to the cap: **6**. The cap decides which of the 8 strong eligible pairs survive; their positions in the Tier-2 order are in the ledger.
- The cap, not the gates, is the binding Tier-2 constraint: 6 of the 9 v02 strong losses are slot-cap losses, and only 3 are gate losses.

## 4. GEN → GEN-ACQ v02 change in first losing stage (strong pairs)

| Class | Count | Pairs |
|---|---:|---|
| both delivered | 89 | – |
| both lost | 6 | Q05/G4V2-DOC-027, Q30/027, Q45/196, Q56/200 (GEN floor, v02 backfill stages); Q10/057, Q22/060 (GEN menu, v02 cap / df) |
| GEN lost, v02 delivered | 3 | Q10/168, Q30/028, Q45/102 (all three recovered in Tier-1 under visible-IDF coverage, which rises when OOV groups leave the denominator) |
| v02 lost, GEN delivered | 3 | Q51/009 (transport, cap), Q55/037 (transport, cap), Q56/199 (weighting, cap) |

Net strong change is zero (92 vs 92). The v02 change moves strong pairs between stages rather than removing them.

## 5. Descriptive slot-budget curve (backfill-eligible set, same order and gates)

This is a mechanism measurement on the exposed population. It is not a proposed parameter and not an evaluation.

| Total pool cap | Strong admitted / 8 | Contextual admitted | Non-relevant admitted | Mean pool per query |
|---:|---:|---:|---:|---:|
| 10 (v02) | 2 | 22 | 156 | 11.2 |
| 12 | 3 | 29 | 238 | 12.8 |
| 16 | 5 | 41 | 429 | 16.2 |
| 24 (delivery budget) | 5 | 61 | 865 | 24.0 |
| 32 | 7 | 68 | 1,311 | 31.7 |
| unbounded | 8 | 88 | 2,689 | 55.4 |

Each extra strong pair costs about 82 non-relevant admissions between caps 10 and 12 and about 95 between 12 and 16. Between 16 and 24 the curve admits 436 more non-relevant pairs and no strong pairs. Between 24 and 32 it costs about 223 per strong pair. Raising the cap alone is therefore not an efficient recall lever on this population.

**Post hoc negative check (not a finding to build on).** Ordering the same eligible set by smallest winner df first, at cap 10, admitted 0 strong, 7 contextual and 173 non-relevant pairs. The medians looked different (strong pairs have median min-df 5.5 against 12 for non-relevant), but the strong pairs are not the rarest within their queries. This hypothesis is rejected.

## 6. Resource costs (R23 population, single host, diagnostic only)

| Quantity | GEN | GEN-ACQ v02 |
|---|---:|---:|
| Touched documents per query | 175.6 | 174.8 |
| Scored pool per query (candidates scored and sorted) | 62.0 | 11.2 |
| Menu per query | 22.3 | 11.2 |
| Delivered per query | 20.5 | 11.2 |
| Delivered bytes per query (title + text, UTF-8) | 9,070 | 5,219 |
| Tokens delivered | not exported | not exported |
| p95 latency, R23 median sweep (µs; not for conclusions) | 249 | 106 |
| Allocations per query (GEN-ACQ v02 report, not re-measured here) | – | 70.3 calls / 2,942 B |

Diagnostic run: two engine builds plus two passes each, with and without the ledger read, took 0.22 s of wall time in total. The ledger read itself costs 0.39 ms (GEN) and 0.41 ms (v02) across 60 queries. The ledger file is 5.5 MB. Release recompile after the additive accessor took 29 s. The analysis script runs in 0.4 s.

## 7. Limitations

1. **Population.** 200 excerpts from 50 files, 60 AI-authored questions, two same-family AI annotation sessions (agreement 11,913 of 12,000 before adjudication) and AI adjudication. Nothing here is human-adjudicated. The corpus is not a sample of the Library.
2. **Small strong-eligible set.** Only 8 strong pairs are backfill-eligible. Every Tier-2 statement rests on eight pairs, and no interval is estimated for them.
3. **Attribution is by coverage arithmetic.** The weighting and transport classes compare each document's own coverage under the two weightings. They are not counterfactual engine runs with one operator removed. Interactions (for example, VisibleOnly also changes the quality gate's inputs) are not separated.
4. **Engine change.** One additive read-only accessor (`DenseIndex::touched_ledger_into`, `ScoredCandidates::touched_ledger_into`) and one new `TouchedLedgerRow` type were added to `src/direct_runtime.rs` and `src/pipeline.rs`. The only deleted line is an import, which now also imports the new type. Identity is verified, not assumed: both passes of both profiles reproduce the frozen R23 raw run on all 60 questions (0 mismatches; see the receipt). `engine.rs`, `pack_eval.rs`, `lib.rs` and the R23 runner hash to the same values before and after the change. The compiled-binary hash of the registered Gate-2 harness was not re-verified.
5. **Menu selection.** GEN-ACQ v02 inherits the frozen GEN menu selection, which is a λ-weighted greedy step. A larger pool can reorder the top ten, so a cap change is not top-10 neutral by construction. Any test must measure the top-10 criterion directly.
6. **Tokens** are not exported by the engine or the reference packer. Byte totals are a proxy only.
7. **Stratum counts are small** (answerable 30 pairs, complementary 31, ambiguous 13, directional 19, identifier 8). Stratum statements are descriptive.
8. **The R23 scored run is treated as exposed.** The parent session described this folder as "not frozen"; the freeze receipt `GATE4_V02_FREEZE_RECEIPT_R23.json` exists and scored execution has been completed. The analysis treats R23 as an exposed population, and no new evaluation is claimed.

## 8. Recommended next experimental intervention

**Pre-register a three-arm Tier-2 budget test on fresh, unexposed material.** Arms: (a) Tier-1 only (Tier-2 cap 0); (b) frozen GEN-ACQ v02 (cap 10, unchanged); (c) Tier-2 cap at the delivery budget (24, unchanged gates and order). Freeze the decision rule before the run.

- **Why this one.** Tier-2 is the only admission stage that trades precision for recall. On R23 it recovers 2 strong pairs for 156 non-relevant admissions. In S01, 223 of v02's 399 top-10 slots were Tier-2 entries, of which 19 were relevant, so the backfill is also where the failed top-10 criterion lives. The test answers the question the R23 evidence leaves open: is Tier-2 worth keeping at all, and at what cap?
- **Primary endpoints.** Delivered strong recall (the R2.3 primary) and the top-10 unrelated count (the criterion v02 failed). Report non-relevant Tier-2 admissions per strong pair recovered, and check top-10 invariance explicitly, because of the menu-selection caveat above.
- **What not to do.**
  - Do not raise the cap alone as the answer: section 5 shows the cost per extra strong pair.
  - Do not adopt the rarity ordering from section 5, which is rejected.
  - Do not replace the Tier-1 floor with a union of uniform and visible coverage: it would admit about 3,580 non-relevant or contextual pairs.

## 9. Files

- `results/G0_ADMISSION_LEDGER_R23.json`: per-profile, per-question ledger of every touched document (coverage under each weighting, winner df, matched groups, pool tier, pool key), plus the identity check. Written by the bin, never overwritten.
- `results/G0_ADMISSION_LOSS_TABLE_R23.json` and `.md`: loss table, transitions, curve, checks.
- `results/G0_ADMISSION_CHECKS_R23.json`: 17 checks, all PASS.
- `results/G0_ENGINE_ACCESSOR_PATCH_R23.diff`: additive engine patch against `results/g0_pre_change_src/`.
- `results/G0_ADMISSION_DIAG_RECEIPT_R23.json`: hashes of inputs, sources, outputs; identity; tests; costs.
- `G0_ADMISSION_ANALYSIS_R23.py` (analysis) and `G0_ADMISSION_DIAG_SOURCE/gate4_v02_admission_diag.rs` (diagnostic bin, copy).

# ROB-00A · D8 Completion pass findings (V01)

**Scope:** the bounded completion pass requested by the owner (2026-12-04). It reuses the S01 and P2 census, raw observations, controls and verified work. It does not repeat the exact-key classification exercise.
**Status:** exploratory, single run, AI-only review, no canonical promotion, no protected access.
**Supersedes in part:** D5 calibration table, D6 H2/H4 statuses, and D7 §1.2 C-ID result. The corrections are in §2 below. Earlier documents are kept as registered snapshots and are not edited.

## 1. Gates

- Engine change: one read-only exporter, `DenseIndex::doc_winner_positions` (`gen-engine-scale-w1/src/direct_runtime.rs`) and `QueryWorkspace::winner_positions_into` (`src/pipeline.rs`). Both take `&self` and a read-only scratch. The census harness `rob00a_census.rs` gains a `winner_positions` field.
- Parity with the exporter on: S01 0/40, P2 0/192, P2B 0/192 mismatches.
- Golden verifier: 7,120 checked, 0 mismatches (run after the exporter build).

## 2. Corrections to earlier results (important)

1. **C-ID at partition level was insufficient.** Earlier C-ID compared class partitions. Two items can exchange an identifier-dependent value without changing the partition. A per-item test shows that `inventory_rank` changes with passage identity: P2 116/768 items, S01 30/6000. The rank is a tie-break on document identity. Every level that includes `inventory_rank` (V1, V1R, V2 as defined in the earlier census) is **uncalibrated**. The earlier "C-ID pass" claims in D5 and D7 are withdrawn.
2. **Part of the P2 "saturation" was identifier-dependent.** At P2 V1, the LOO gain is 0.405. Removing rank leaves 0.384 (V1S). The rest is order-sensitive score, which is structural (see 3 and 4). Earlier attribution to lexical templates alone was incomplete.
3. **`score_bits` is order-sensitive.** Under a bag-preserving permutation of each passage, `score_bits` is unchanged for 31% of P2 pairs and 90% of S01 pairs. It was previously counted as acquisition-level in V1.
4. **Within-query grade destruction does not remove query-level structure.** On P2B, the within-query permutation keeps each query's grade composition, so the LOO gain stays positive at V0 (+0.012), V1A (+0.006) and V1S (+0.002). The global permutation destroys it at every level. Under the global rule every level passes (§4). Within-query results are kept and reported as a rule failure (D-10).

## 3. Acquisition versus structural boundary (completion item 1)

Bag-preserving permutation test (`instruments/bag_permute.py`, seed 20261204). Fraction of pairs whose field is unchanged:

| Field | P2 | S01 | Class |
|---|---|---|---|
| touched, coverage_bits, scored, tier | 1.00 | 1.00 | bag-invariant |
| strength_bits (per-group winner strengths) | 1.00 | 1.00 | bag-invariant |
| inventory_rank | 1.00 | 1.00 | bag-invariant, but identifier-dependent (C-ID) |
| in_menu, selected, delivered | 1.00 | 0.999 | outputs |
| score_bits | 0.31 | 0.90 | **order-sensitive (structural)** |
| winner_positions | 0.29 | 0.86 | **order-sensitive (structural)** |

Defined levels (`analysis/quotient_census.py`):
- **V1A** = V0 + scored, tier, strength_bits. Bag- and identifier-invariant acquisition.
- **V1S** = V1A + score_bits. Adds the order-sensitive score.
- **V2A** = V1A + winner_positions. Adds positions.
- V1R = V1A + inventory_rank (identifier-dependent; reported only to attribute gain).
- V1 = V1S + rank (the earlier census level).

## 4. Calibration (`raw/controls_v2_summary.json`, `analysis/controls_v2.py`)

Rules: C-ID per item (all items keep their key); C-SHORT analysis-level injection (strict); C-DEST-global (100 seeded permutations across all pairs, mean LOO gain ≤ 0); C-LABEL-structure (declared grade-3 count per query, P2B).

| Cell | C-ID | C-SHORT | C-DEST-global | Other | Status |
|---|---|---|---|---|---|
| P2 · V0, V1A, V1S, V2A | pass | pass | pass | P2 label-path checks pass (controls.py) | calibrated |
| P2 · V1R, V1 | **fail** (652/768) | pass at V0–V2A; fail at V1R, V1 | pass | — | uncalibrated |
| P2B · V0, V1A, V1S, V2A | pass | pass | pass | structure pass 192/192 | calibrated |
| P2B · V1R, V1 | **fail** (560/768) | pass | pass | — | uncalibrated |
| S01 · V0, V1A, V1S, V2A | pass | **fail by one item** (LOO −0.0002 vs 0.0) | pass | — | uncalibrated under the strict rule |
| S01 · V1R, V1 | **fail** (5970/6000) | pass | pass | — | uncalibrated |
| Any · V5 claims | n/a | n/a | n/a | C-PREM not implementable | uncalibrated |

Within-query C-DEST (rule of D7): P2 V1A +0.0004 (fail), P2B V0–V1 positive (fail), S01 pass. Reported as a rule limitation (§2.4), not as a pass.

## 5. Completion census (`raw/completion_census_summary.json`)

| Level | P2 conflicting mass | P2 LOO gain | P2B conflicting mass | P2B LOO gain | S01 conflicting mass | S01 LOO gain |
|---|---|---|---|---|---|---|
| V0 | 0.333 | +0.165 | 0.281 | +0.219 | 0.369 | −0.0002 |
| V1A | 0.083 | +0.322 | 0.229 | +0.250 | 0.357 | −0.0002 |
| V1S | 0.021 | +0.384 | 0.073 | +0.344 | 0.357 | −0.0002 |
| V2A | 0.021 | +0.384 | 0.073 | +0.344 | 0.357 | −0.0002 |
| V1 (superseded, ID-dependent) | 0.000 | +0.405 | 0.021 | +0.344 | 0.355 | 0.000 |

Read: on controlled instruments, the order-sensitive signal (score or positions) raises out-of-sample gain from +0.32 to +0.38 (P2) and from +0.25 to +0.34 (P2B). On S01, no level gives an out-of-sample gain over the base rate.
Positions and the order-sensitive score are redundant: V1S and V2A are identical in gain.

## 6. Source-backed context (completion item 3, H3)

Heading overlap: count of distinct content tokens (length ≥ 3, non-stopword) shared by the query and the passage title. Title is the source-backed heading exported by the S01 world file.

| Key | Conflicting mass | LOO gain |
|---|---|---|
| V2A | 0.357 | −0.0002 |
| V2A + title overlap | 0.341 | −0.0003 |
| V1 + title overlap | 0.339 | −0.0002 |
| V2A + title overlap, injection check | 0.000 | 0.000 |

The in-sample reduction is reproduced by the injection control (unique value per item), and out-of-sample gain does not rise. **H3 is rejected for heading context.** Source-backed identity bindings and scope were not exported, so H3 is untested beyond headings.

Heading overlap is associated with delivery: 53 of 130 delivered relevant pairs have overlap > 0, against 7 of 36 failures. That is a retrieval association, not a classification gain.

## 7. Sufficiency instrument, H4 (completion item 4)

P2B premise family: 8 worlds, 128 pairs (8 × 16). Oracle labels are construction-time, evaluator-only (`inputs/p2b_oracle_evaluator_only.json`), and are read only by `analysis/completion_analysis.py`. Items: 16 underdetermined (grade 1, premise withheld), 72 determined grade 0, 32 determined grade 3, 8 determined grade 1.

| Level | Residual conflict items | Underdetermined among them | Share |
|---|---|---|---|
| V1A | 176 | 0 | 0.0 |
| V2A | 56 | 0 | 0.0 |
| V1 | 16 | 0 | 0.0 |

**H4 is not supported on this instrument.** The underdetermined items did not collapse into determined classes, so the residual conflicts are among determined items. The sample is small (16 underdetermined items). The oracle is a construction label, not a human sufficiency judgement. It is evaluator-only and has not been validated.

## 8. Fragmentation, H5 (completion item 6)

Meaning-preserving pairs = same gold-3 passage pair under the near-duplicate family (the same meaning, reordered or paraphrased), counted per query.

| Level | Pairs | Split | Share |
|---|---|---|---|
| V0 | 48 | 32 | 0.67 |
| V1A | 48 | 32 | 0.67 |
| V2A | 48 | 48 | **1.00** |
| V1 | 48 | 48 | 1.00 |

Positions split every reordered or paraphrased duplicate. **H5 is supported (descriptive), and positional information is the main source of fragmentation.** Retrieval is not harmed: P2B delivered 280 of 280 relevant pairs.

## 9. Hardened contrasts (completion item 6)

P2B (48 worlds, 768 pairs; families: paraphrase positives, negation with overlap, bag-identical order contrasts, quantifier scope, near-duplicates, and withheld premise). Gate: parity 0/192.
Effect on saturation, measured as LOO gain: at V0, P2B is not harder (+0.219 against +0.165 on P2). At the bag-invariant level V1A it is harder (+0.250 against +0.322). At the order-sensitive level it reaches +0.344, against +0.384 on P2. So the hardening lowers the bag-level gain but does not remove the structural separation. The contrasts are still templated, and this is a declared limitation.

## 10. Thirty-six S01 failures (completion item 5)

Failures = relevant pairs whose first failing boundary is not delivery: touched_not_scored 21, not_accessible_lexically 15.

| Cut | Result |
|---|---|
| Relation tag | alias 9 of 23 (39%); scope_difference 5 of 10 (50%); support 22 of 118 (19%); equivalence 0 of 11; contradiction 0 of 4 |
| Grade | 29 grade 1, 6 grade 2, 1 grade 3 |
| Source type | opened_workspace_excerpt 25 of 96 (26%); controlled_contrast_fixture 11 of 70 (16%) |
| Query | Q29 alone: 9 of its 14 relevant pairs fail. 19 of 40 queries have any failure; without Q29, 27 failures in 18 queries |
| Observation class | 34 of 36 in a conflicting V2A class; 2 in a singleton class |
| Title overlap | 7 of 36 failures have overlap > 0 |

**Prioritised deficits.** (1) Alias resolution at lexical access, concentrated in Q29: 9 of its failures are alias-tagged and mostly `not_accessible_lexically`, so the query's surface forms do not reach the document lexically. The exact surface mismatch was not inspected token by token. This is the largest single cluster. (2) Scope and quantifier differences, half of which fail. (3) Support items not touched by lexical access (22 failures), mostly grade 1. Equivalence and contradiction have no failures in this sample, which is too few to rank them.

Per-query cross-tab is in `raw/completion_analysis.json` (`S01_36_failures`).

## 11. Natural-source families (completion item 7): explicit account

- **Built:** S01 only. One world, 150 passages, 40 queries, 6,000 pairs. It has two source types. `opened_workspace_excerpt` (3,200 pairs, 96 relevant) is one corpus of workspace documents. `controlled_contrast_fixture` (2,800 pairs, 70 relevant) is fixture material written for contrast.
- **Not built:** the 24 natural-source families required by the pre-registration (software, scientific reports, technical specifications, historical records). No labelling protocol was run for them, and single-annotator labels would be unvalidated.
- **Transfer scope:** every natural-source result in this completion pass applies to one workspace corpus. No claim transfers to other source families. The natural-source controls (C-SHORT and C-DEST) have one instrument, so transfer is unmeasured.

## 12. Hypothesis status after completion (D6 update)

| H | Status | Basis |
|---|---|---|
| H1 collapse | supported (descriptive), calibrated cells | P2B V0 0.281; S01 V1A 0.357 |
| H2 positional | supported on controlled instruments, null on S01; undecided under the pre-registered rule (P3 absent) | V1A→V2A: P2 0.322→0.384, P2B 0.250→0.344, S01 0 |
| H3 source-backed | rejected for heading context; identity and scope untested | §6 |
| H4 underdetermination | not supported on the P2B instrument (small sample, construction oracle) | §7 |
| H5 fragmentation | supported (descriptive); positions are the main driver; no retrieval harm observed | §8 |

## 13. Deviations added in this pass

- **D-10:** the within-query C-DEST rule is insensitive to query-level composition. The adopted rule is the global permutation. The rule change was made after the within-query failure on P2B was observed. Both results are reported.
- **D-11:** C-LABEL (generic contrast rule) misfires on negation and quantifier queries that accept a contrast passage. Replaced with declared construction counts per query, which is label-internal and not a semantic validation.
- **D-12:** the C-ID correction (§2.1) withdraws the earlier partition-level pass.
- **D-13:** the S01 C-SHORT strict rule fails by one item at V0–V2A. Reported as failing, not rounded.

## 14. Artefacts

- Exporter: `gen-engine-scale-w1/src/direct_runtime.rs`, `src/pipeline.rs`, `src/bin/rob00a_census.rs`.
- Generators: `instruments/bag_permute.py`, `instruments/p2b_generate.py`.
- Analysis: `analysis/quotient_census.py` (levels V1A, V1S, V1R, V2, V2A), `analysis/completion_census.py`, `analysis/controls_v2.py`, `analysis/completion_analysis.py`.
- Raw: `raw/*_census_rows_v2.json` (S01, P2, P2B, permuted sets, reversed sets), `raw/completion_census_summary.json`, `raw/controls_v2_summary.json`, `raw/completion_analysis.json`, `raw/p2b_parity.json`, `raw/p2_parity_v2.json`, `raw/s01_parity_v2.json`.

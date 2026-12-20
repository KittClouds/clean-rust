# THIST-GF01-ERRATA-V01 (append-only corrections)

Campaign `thist-living-atlas-gf-01-v01`. Written 2026-12-13 at closeout, under the OWNER GO "GF01 · Preservation and Closeout". Authority: proposed. Qualification: HOLD. Review: one AI engineer, not independently verified.

The registered files and Library records are **left unchanged**. Where this file disagrees with them, this file is the correction. The check was targeted at the owner's questions and at headline claims. It is not an exhaustive re-verification of every figure. No held-out query was scored again for this file; every number below comes from the preserved raw results.

## E-01 · 16,960 census rows vs 16,956 evaluated rows

| Admitted population | Generations | Rows |
|---|---:|---:|
| Hall (Foxglove books A–H) | 8 | 15,932 |
| Library | 1 | 512 |
| Notebook | 1 | 512 |
| **Evaluated (FOX + LIB + NB)** | **10** | **16,956** |
| `foxglove-r03-live`, censused only | 1 | 4 |
| **Census total** | **11** | **16,960** |

The four rows are generation `4df794709d735003b0a5d53dd1ed2aaa29c35fffeea53c8dd97eeb95af35bdc3`, label `orraenix-r03-foxglove`, store `D:\orraenix-workbench-r03-live-20261211-a002\stores-a002\first-breath-foxglove.sqlite`:

| Ordinal | Source | Revision | Bytes |
|---:|---|---|---|
| 0 | `foxglove::fg-note_81f7bba22a644b70` | `…-v1` | 0–2271 |
| 1 | `foxglove::fg-note_5021da7108344c3f` | `…-v2` | 0–2503 |
| 2 | `foxglove::fg-note_fae38108b9764c91` | `…-v2` | 0–1756 |
| 3 | `foxglove::fg-note_7a488c869a634a0a` | `…-v1` | 0–2622 |

All four source revisions also appear in the Hall, as two passages each. No vector is byte-identical (maximum cosine to any Hall vector 0.966–0.994). The four rows entered no fit, split or evaluation (`scripts/common.py`, `POPS`).

The census report calls this store "superseded by Hall". That wording was an inference and is **not established**: `serve-live.json` under `…-a003` still names generation `4df79470…` as its `foxglove` generation. The handoff's "16,960 … vectors, with Hall 15,932 and Library and Notebook 512 each" omits these four rows.

## E-02 · Direction of the score-error / decision-margin ratio

**The registered a004 record is wrong.** It says: "Rank-10 margin p50 0.002 is 5-9x the true reduced-rank error and about 170x the bound." The direction is reversed. **The error and the bound are larger than the margin.** `THIST-NEGATIVE-RESULTS-LEDGER-V01.md` N-03 has the same reversal ("the rank-10 margin (p50 0.002) is 5–9× the true score error").

Corrected figures (FOX, global PCA; rank-10 margin p50 = 0.00195 over all 516 TQ queries; errors over all pairs of the 143 held-out TQ queries):

| Ratio to the rank-10 margin | rank 96 | rank 192 |
|---|---:|---:|
| True \|s−ŝ\|, median | 5.5× | 3.3× |
| True \|s−ŝ\|, RMS | 8.8× | 5.4× |
| Certificate bound, median | 174× | 105× |

"5–9×" is the **rank-96** figure. At rank 192 it is **3.3–5.4×**. The closing chat summary's "even at rank 192 … 5–9×" was also wrong. These are all-pair score errors, not errors at the two boundary rows; the direct evidence that ranking is lost is the measured Recall@10.

## E-03 · What the "≈8× storage advantage" describes

It describes **only the compressed code payload that is scanned**. It is not a saving in resident memory for the refined mode, or in retained storage.

| Measure | Bytes per row | vs raw f32 (3,072) |
|---|---:|---:|
| PHXTQ001 payload (scanned codes) | 397.1 | 7.7× smaller |
| Compact profile resident (codes, scale, id); approximate only, held-out Recall@10 0.918–0.973 | ≈396 | ≈7.8× smaller |
| **Refined profile resident** (codes plus the exact f32 slab) | ≈3,468 | **1.13× larger** |
| Retained payloads with exact custody (PHXEM001 3,168.3 + PHXTQ001 397.1) | 3,565.4 | **1.16× larger** |
| Observed SQLite store files, 10 evaluated stores (102,002,688 B / 16,956 rows) | ≈6,016 | ≈2× larger |

The refined figure follows from the organ source (`organ.rs` holds `exact: Option<Vec<f32>>` when refined). It is not a measurement of a running organ. The incumbent arm that returned the exact top-10 (refined32) therefore has **no memory or storage advantage** over a plain f32 array. Its measured advantage is latency. This corrects "8× less hot storage" (baseline frontier §4), "8× smaller in hot storage" (handoff §1) and "about 8× less storage" (chat summary).

## E-04 · Membership, order and certification are three different claims

1. **Top-k membership.** First Breath refined32 had tie-robust Recall@10 = 1.000 in all nine held-out cells (FOX, LIB, NB × TQ, TD, DQ).
2. **Ordered parity.** The same nine cells had `ordered_top10_exact` = 1.000 against the f64 reference.
3. **Certification.** **None for First Breath.** Claims 1 and 2 are observations on those queries. The organ's own limitation text says globally exact membership is not established for a shortlist.

**What the arm named "B1 refined" actually was:** the owned search kernel over the live PHXTQ001 payload bytes, followed by an **f64** rescore written in the THIST harness, taking depth 32 **per generation** (up to 256 rows on FOX, 32 on LIB and NB) and merged. It did not run through the organ's admission, passport checks, permission filter or its **f32** rerank. The organ's latency and ordered parity were not measured.

**Certified atlas arms** are different in kind: every row is either rescored exactly or excluded because its upper bound is below τ, so membership is certified over the whole population for the f64 score of stored f32 values. The support is the mathematical argument, seven tests and an audit of 97.4 M pairs. It is not a machine-checked proof.

## E-05 · "First Breath dominates every Atlas arm" is false

The a004 record and baseline frontier §4 say this, and §4 adds that B3 is "the only arm faster than B1". Both are wrong. On held-out FOX TQ, several approximate atlas arms are faster than refined32 (2.02 ms): B3 0.54, B6 1.35, B2 r96 1.38, B5 1.58, B8 1.66, B4 1.84 ms. All of them lose 32–58% of the exact top-10 (Recall@10 0.416–0.675).

Correct statement: B1 refined32 is at least as good on **both** latency and recall (Pareto dominance) than every certified atlas arm and the slower approximate arms (B2q8 r192, B4q8 r192). Against the faster approximate arms it is a trade of latency for recall. The verdict does not change for the exact-result requirement.

## E-06 to E-11 · Smaller figure corrections

| # | Where | Published | Correct (from preserved raw results) |
|---|---|---|---|
| E-06 | Residual atlas §6 | Recall@10 falls 33–47% under shift | **11–47%** |
| E-07 | Query participation §3; ledger N-05 | B6 in-sample dev-loss reduction −45% at r96 | **−52%** at r96 (−45% is r64) |
| E-08 | Decision margin §3 | LIB margins lost at r192: 0.688 | **0.769** (NB 0.686 is correct) |
| E-09 | Ledger N-08 | DQ scores 12–30 points above TQ | **3–30 points** (FOX 17–30, LIB 8–12, NB 3–6) |
| E-10 | Baseline frontier §4; handoff §2 | Regional charts add 4–7 points at r96–r192 | **3–7 points** (held-out r192: 2.5–3.0) |
| E-11 | Handoff, ledger N-01, residual atlas §3, a004 record | Certified arms refine 95–100% of rows | True for FOX TQ. Held-out LIB DQ refined **about 90%** |

## E-12 · "Shared Atlas" was tested as transfer only

The shift control fitted a basis on one habitat and applied it to another. **A basis fitted on the pooled Hall, Library and Notebook rows was never built or tested.** The supported statement is that cross-habitat transfer of a single-habitat global PCA r96 basis is rejected within measured scope. A pooled shared basis is **unavailable due to missing evidence**. B8 ("shared + chart") shares a basis across charts inside one habitat.

## E-13 · The held-out runner was executed a second time

Reports say held-out was scored once. The held-out **metrics** were computed once, from one run of the `heldout` stage. Later, a memory probe **re-executed** `FOX-heldout-TQ.config.json` (all its arms) to read peak working set (97.5 MiB). Its output went to `FOX-resource-probe.out.json`, which was not opened, scored or used; the probe did not capture an exit code. The held-out split was also read by the planned `shift` stage and, after scoring, by the descriptive anatomy and residual-error analyses. None of these fed a fit or a selection.

## E-14 · Attempt ledger: two incidents were not in the a002 record

The ledger says A-RUN-01 (Windows filename error) and A-EMB-01 (embedder not yet built) were "folded into a002 record". **They were not**: a002 describes only the B6 gradient failure. They are preserved in the ledger and in the a005 closeout record.

Closeout tooling incidents, not scientific attempts: the first registration readback reported `false` because `source_read` was called without `domain`; the corrected run overwrote that `READBACK.json`. The first manifest run failed on a text-encoding error and was rerun.

## E-15 · One result file had no saved source

`results/T01-RESIDUAL-ERROR-HELDOUT-V01.json` was produced by an inline command that was not saved as a script. `closeout/residual_error_transcribed.py` transcribes that command from the session record. It has **not been re-run** (that would read the held-out queries again), so it is not verified to reproduce the file.

## Unchanged and preserved

- Evaluation lock addendum A: D-01 (dev timing single repetition; selection and held-out best-of-3; selection used no dev latency) and A-FIT-01 (B6 gradient fix before any evaluation).
- Title-derived queries (TQ, TD) and the known-item proxy remain **exploratory**. No human relevance judgement exists.

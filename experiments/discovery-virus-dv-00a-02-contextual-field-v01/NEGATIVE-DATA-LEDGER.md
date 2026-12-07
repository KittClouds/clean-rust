# DV-00A.2 Negative Data, Integrity & Controls Ledger (`NEGATIVE-DATA-LEDGER`)

**Campaign:** `discovery-virus-dv-00a-02-contextual-field-v01`  
**Receipts:** [`artifacts/receipts/NEGATIVE-CONTROL-RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/artifacts/receipts/NEGATIVE-CONTROL-RECEIPT.json), [`SUPERVISION-LEDGER.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/SUPERVISION-LEDGER.json), [`INDEPENDENT-REPLAY-RECEIPT.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02-contextual-field-v01/INDEPENDENT-REPLAY-RECEIPT.json)

---

## 1. Automated Integrity & Negative Controls (`5/5 PASS`)

| Control ID | Criterion | Result | Observed Evidence |
|---|---|---|---|
| `NC1_ANTI_LEAKAGE` | Zero eval roots, identities, duplicate groups, or unfamiliar surfaces leaked into train/qual/cal/vocab | **PASS** | `overlap_roots=0`, `overlap_id=0`, `leaked_us=0`, `vocab_leaks=0` |
| `NC2_ZERO_LEXICON_EVAL_MATCH` | `TrainLexicon` (`A0` over `S32` surfaces) matches `0` unfamiliar `US_FC`/`US_UC` mentions | **PASS** | `us_mentions=520`, `train_lex_matches=0` |
| `NC3_SENTENCE_BARRIER` | Zero native `A1` candidates cross sentence boundaries | **PASS** | `cross_sentence_candidates=0` |
| `NC4_NONENTITY_FILLER_SUPPRESSION` | Contextual discrimination (`A3_LOGISTIC`) suppresses ordinary common-noun slot fillers vs `A1` | **PASS** | `a1_false_admissions=256`, `a3_logistic_false_admissions=0` |
| `NC5_SCRAMBLED_LABEL_COLLAPSE` | Randomly shuffling grounded seed labels collapses `A3_LOGISTIC` Joint Typed F1 | **PASS** | `grounded_joint_f1=0.9287`, `scrambled_joint_f1=0.0279` |

---

## 2. Preserved Negative Results & Instrument Corrections

1. **Generative `A4` Log-Odds vs. Boundary-Shifted Native Candidates (`A2-A3-A4-COMPARISON-REPORT.md`):**
   - Naive `A4_CONTEXTUAL` (`eF1 = 0.2336`), `A4_BOUNDED` (`0.2664`), `A4_BACKOFF` (`0.4088`), and `A4_GLOBAL` (`0.5268`) achieve `96.56%–100.00%` conditional typing accuracy on `S32` and `>90%` F1 on exact `GoldOracle` spans, **yet suffer severe false positives on shifted native `A1` spans** (`P = 0.1322–0.3611`, `neFAR = 0.2500–0.5820`) because `C3`/`C4` and `L1` clues fire simultaneously on overlapping wrong-boundary candidates. Preserved honestly rather than hidden.
2. **Symmetric 5-Class Margin Abstention Failure Mode (`CALIBRATION-AND-ABSTENTION-REPORT.md`):**
   - Pooled top1−top2 margin assigns the highest scores (`>= 0.99998`) to trivial `NONENTITY` rejections (`~89.6%` of native candidates), causing lower pooled-margin coverage targets (`<= 0.75`) to drop positive entity predictions first (`0.9287` → `0.6633` → `0.0000` Exact F1).
3. **Host CPU Contention (`PROVISIONAL_PARTIAL_ISOLATION`):**
   - `45` child windows measured continuous `GetSystemTimes` host busy CPU `min 10.77% / median 20.49% / mean 21.44% / max 36.36%`. Timing runs remain conservative upper bounds (`PROVISIONAL_PARTIAL_ISOLATION`), not cleanroom hardware floors.
4. **In-Run Engineering Bugfixes Preserved Before Frozen Benchmarks:**
   - Initial prototype failed `NC1` with `leaked_us = 4` because `F08` generated 4 duplicate 3-word non-entity phrases across family orderings; fixed via cross-family normalized surface uniqueness (`used_all_surfaces` in `corpus_synth.rs`).
   - Initial `build_training_examples` omitted overlapping non-exact spans from negative boundary supervision and left `C3`/`C4` unscaled by `sqrt(len)`, collapsing `A3_LOGISTIC` precision to `~0.10`; fixed cleanly prior to `bench`.
   - Initial `scorer.rs` counted `cand.origin != TrainLexicon` into `novel_predicted`, inflating the denominator with `FS_*` slot candidates; replaced with non-eval surface set check before `bench`.

---

## 3. Determinism & Independent Replay Verification

- **Per-run determinism (`bench-summary.json`):** `100%` (`15/15` benchmark cells produced `distinct_output_hashes = 1` across all `90` measured runs).
- **Independent Replay (`INDEPENDENT-REPLAY-RECEIPT.json`):** `6/6` child replay processes matched their recorded `bench-summary.json` SHA-256 digests (`all_match: true`).

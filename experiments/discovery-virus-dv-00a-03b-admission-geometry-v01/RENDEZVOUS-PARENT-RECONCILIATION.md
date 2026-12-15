# DV-00A.3b-R · Stage R0 · Parent Rendezvous Reconciliation & Supervision Authority

**Machine Receipts:** `SUPERVISION-AUTHORITY-RECEIPT.json`, `N2-N4-PARITY-RECEIPT.json`, `HYPOTHESIS-AND-GATE-CROSSWALK.json`, `BENCHMARK-IDENTITY-RECONCILIATION.json`

## R0.1 · Exact Supervision Accounting (`S32` & `4,096`-Doc Populations)
- **`seed0_s32.jsonl` (`149` docs):** `160` selected observations = **`128` supported entity positives** + **`32` `D1` contract-derived non-entities** (NOT `160` positives!). Parent `STAGE-L2-L4-RESULTS.json` reported `450` negatives = **`32` explicit `D1` non-entities + `418` additional boundary-overlap derived negatives** (`32 + 418 = 450`).
- **`strict_primary_acq_stratified_4096.jsonl` (`4,096` docs):** `24,930` aligned entity positives (`19,123` supported typed + `5,490` out-of-ontology + `317` misc; `84` unaligned skipped), `2,751` explicit `D1` non-entities, **`302` `U1` unresolved mentions (kept strictly masked!)**, `40,548` known out-of-task nominals/pronominals, and **`216,018` total lawful distinct `P6` negative candidates** (exceeding `AG4 1:8 = 199,440` with zero shortfall!).

## R0.2 · Exact `N2` vs `N4` Parity Defect (`N2-N4-PARITY-RECEIPT.json`)
- **Confirmed Implementation Defect:** `exact_example_stream_identical = True` (`4222` == `4222` examples, `0` feature diffs, `0` label diffs, `0` weight diffs).
- **Exact Root Cause:** `strict_primary_acq_stratified_4096.jsonl` is ordered by source, so parent `&acq_strat_4096[..512]` contained **only `1` source** (`atlas:source:crossner:v1`, `512` docs). That made `N4`'s `per_src_cap = 1200 / 1 = 1200` completely inactive, and because both `N2` and `N4` assigned `priority = 3` to overlapping partials and exhausted `neg_per_doc_cap = 5` / `total_neg_cap = 1200` on the exact same spans, `N2` and `N4` trained bit-identical models.

## R0.3 · Four-Tier Negative Supervision Authority Audit (`AG-NC08`, `AG-NC09`)
| Authority Class | Count in `4,096` `P6` Non-Gold Candidates | Treatment |
|---|---:|---|
| `BOUNDARY_CONTRAST_NEGATIVE` | 89,107 | Lawful negative |
| `CONTRACT_DERIVED_NEGATIVE` | 126,751 | Lawful negative |
| `HUMAN_GROUNDED_NEGATIVE` | 160 | Lawful negative |
| `UNRESOLVED_CANDIDATE` | 469 | Strictly MASKED (never negative!) |

- **Strict-Seed Non-Inference Control (`AG-NC09`):** On `seed0_s32.jsonl`, **`19,989` unselected disjoint `P6` candidates** remained strictly masked as `UNRESOLVED_CANDIDATE`, allowing only `1` `D1` + `661` boundary-contrast negatives.

## R0.4 · Scientific Contract Crosswalk & Unit Errata (`HYPOTHESIS-AND-GATE-CROSSWALK.json`)
- **Primary Inherited Objectives (preserved):** Exact `P >= 0.80`, `novel_R >= 0.60`, `Shortrun p50 <= 50 ms`, `p95 <= 100 ms`, `DEV_ORIGINAL >= 0.9605`. Note that parent `K3 p95 = 74.91 ms` (and current 6-channel `K3 p95 = 85.40 ms`) **PASS** the original `<= 100 ms` `p95` objective, while `p50` (`66.07 ms` / `71.65 ms`) fails both `<= 50 ms` and stricter `<= 45 ms`.
- **Stricter Rendezvous Engineering Targets (reported separately):** `P >= 0.85`, `novel_R >= 0.65`, `p50 <= 45 ms`, `p95 <= 55 ms`.
- **KiB vs KB Unit Correction:** Parent `706,496 B = 689.94 KiB` (not `706.5 KiB`); parent `U4 177,632 B = 173.47 KiB` (not `177.6 KiB`). All `DV-00A.3b-R` reports use exact bytes and exact `/1024` KiB.

## R0.5 · Stage L10 vs L11 Shortrun & `W7_ORIG_RUNON_25K` Reconciliation (`BENCHMARK-IDENTITY-RECONCILIATION.json`)
- **L10 (`13,962 cands / 1,002 outs`) vs L11 (`13,872 cands / 891 outs`):** Parent L10 unioned the live Phoenix `R05` entity registry (`+90` lexicon candidates -> `13,962`) and used natural-only calibration (`1,002` outputs, 5-ch path), whereas L11 used synthetic `DEV` lexicon (`13,872`) + pooled `CAL4_MIXED` (`891`). In `DV-00A.3b-R` Stage R7, BOTH full-path benchmarks and `A5` stage breakdowns execute the **identical `13,872`-candidate `P6` stream** and **identical 6-channel `q+r+u` model** (`AG-NC25`).
- **`W7_ORIG_RUNON_25K` (`159,398 B`, `25,706` tokens, `1` sentence):** `0` raw `P6` candidates because all tokens are lowercase `'alpha beta gamma delta epsilon '` (0 lexicon, 0 A1 slots, 0 G1Shape, 0 BF5 above `b02`). Confirms zero false-positive leakage on lowercase run-on text, NOT preserved entity sensing under adversarial run-on.

# NEON-S01 — Closeout Report: Constraint Release & Retrieval Ceiling

**Protocol:** [NEON-S01-PROTOCOL.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S01-PROTOCOL.md) (`NEON-S01-PROTOCOL-v2`)  
**Pre-Execution Commitment Manifest:** [NEON-S01-COMMITMENT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S01-COMMITMENT-MANIFEST.json) (`SHA-256: 41a754cf1417a5a79d73ff56ac1b8d3d775cc9db7730553e800b8437c62ba434`, sealed `neon_s01_eval.exe` `76ea4fe95a47e2099dc5ec07451dd3db78f0bb4be046d3978e72158a10431b8a`)  
**Amendment Ledger:** [NEON-S01-AMENDMENT-LEDGER.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S01-AMENDMENT-LEDGER.json) (`NEON-S01-EXPERIMENTAL-DESIGN.md` `863dcd7a...` preserved untouched)  
**Raw Campaign Data:** [s01_dev_campaign_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s01_dev_campaign_results.json) (`SHA-256: f874efba0480b1e622a9f514212fd3f8e330f7523711fbb1244a07ff8f313a5e`)  
**Post-Execution Disposition:** `NEON_S01_COMPLETE / CANDIDATE_SUCCESSOR_S02_A_TRIGGERED (HOLD_FOR_REVIEW) / NO_S02_EXECUTION_AUTHORIZED / FRESH_QUALIFICATION_HOLD / PHOENIX_INDEPENDENT`

---

## 1. Reference Parity Verification (`s01_orig_ref_parity_audit.json`)
- **Audit Receipt:** [s01_orig_ref_parity_audit.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s01_orig_ref_parity_audit.json) (`SHA-256: 4cfd911dac3a1f01bce49cb78f77b74c991560f1d92bb06b5d434e71458b5c7f`, `divergence_detected: false`).
- **Three-Way Distinction Recorded:**
  1. **Historical Aggregate & Per-Corpus Parity:** `0` diffs (`1e-12` tol) across all `10,363` BEIR DEV queries (`L0_literal` & `It3_RevC`, `arguana`/`quora`/`trec-covid`/`scidocs`, `non_quora_combined`, `pooled_micro`) against [it3_revc_dev_ablation.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-03/rev_c/results/it3_revc_dev_ablation.json).
  2. **Standalone Fast-vs-Naive Parity:** `0` mismatches across `10,363` queries (`eager`, `lazy100`, `lazy10`).
  3. **Archived Original Per-Query Outputs:** `20/20` `revc_20case_repair_suite_details` verified; full `10,363` BEIR DEV ordered doc IDs/scores `.jsonl` was **unavailable in the DEV archive** (`it3_revc_dev_ablation.json` logged corpus aggregates + `20` regression details; `it3_revc_heldout_predictions.jsonl` is retired `HELD_OUT` and untouched).

---

## 2. Exhaustive Development Instrument (`150` Docs $\times$ `40` Queries = `6,000` Pairs)
- **Committed Files:** [s01_exhaustive_corpus.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/instrument/s01_exhaustive_corpus.json) (`91a005ca...`: `80` opened workspace excerpts + `70` controlled contrast fixtures), [s01_exhaustive_queries.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/instrument/s01_exhaustive_queries.json) (`3f8e735e...`: `8` low/zero overlap, `6` high-overlap distractor, `6` reversed role, `6` polarity/modality, `6` identifier/cross-notation, `4` ordinary lexical, `4` complementary evidence).
- **Dual Blind Calibration & Resolution:** Reviewed independently by two arm-blind `research` subagents (`f046d436` for `Q01`–`Q24`, `d64cf4f9` for `Q17`–`Q40`) before any S01 retrieval code ran. Over `1,200` duplicate overlap pairs (`Q17`–`Q24`, `20.0%`): **`99.0%` raw grade agreement**, **`98.5%` tag agreement**, **unweighted Cohen's $\kappa = 0.7741$**, **quadratic weighted $\kappa = 0.9402$**; all `18` disagreements preserved in [s01_annotation_disagreements.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/instrument/s01_annotation_disagreements.json) (`6e81fa6a...`) and locked in [s01_exhaustive_qrels_frozen.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/instrument/s01_exhaustive_qrels_frozen.json) (`39ac04b1...`, `166` non-zero pairs, `0` unjudged).

### A. Factorial Constraint Release (`B–E`, `s = 0.50`) & Headroom Budget (`@10` Primary)
Every query had `U_D > 0` (`zero_denom_queries = 0`). Natural and Fixed-Inventory regimes gave identical DCG (`B == B_fix`, `C == C_fix`, `D == D_fix`, `E == E_fix`), separating ranking from lazy pruning (`lazy_checked_B = 500` vs `eager_checked_B = 725`):

| Cutoff | `A` (`L0`) | `B` (Frozen) | `C` (Unlock) | `D` (AlwaysGen) | `E` (BothRel) | `F_100` (`U_C`) | `F_1000` / `F_all` | `PreGuard` | `G` (`U_D`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`@10` (Primary)** | `6.3788` | `6.3840` | `6.3811` | `6.3840` | `6.3811` | `7.5048` | `7.5048` | **`8.1600`** | **`9.1091`** |
| `@5` | `6.1103` | `6.1228` | `6.1223` | `6.1228` | `6.1223` | `7.4054` | `7.4054` | `7.9785` | `8.7369` |
| `@20` | `6.4249` | `6.4565` | `6.4535` | `6.4565` | `6.4535` | `7.5048` | `7.5048` | `8.1872` | `9.1428` |
| `@100` | `6.4249` | `6.4565` | `6.4535` | `6.4565` | `6.4535` | `7.5048` | `7.5048` | `8.1872` | `9.1428` |

- **Normalized Factorial Effects & Budget (`@10`, `95%` Paired Bootstrap CI):**
  - Realized vs `G`: `B = 69.71%`, `E = 69.42%`
  - $\Delta_{\text{lock}} (C - B) / U_D$: **`-0.29%`** (`95% CI [-2.96%, +2.26%]`)
  - $\Delta_{\text{trig}} (D - B) / U_D$: **`0.00%`** (`95% CI [0.00%, 0.00%]`)
  - $\Delta_{\text{comb}} (E - B) / U_D$: **`-0.29%`** (`95% CI [-2.96%, +2.26%]`)
  - $\Delta_{\text{inter}} (E - C - D + B) / U_D$: **`0.00%`**
  - **Ranking Headroom ($H_R = (U_C - D_E)/U_D$):** **`12.10%`** (`95% CI [7.24%, 17.42%]`)
  - **Discovery Headroom ($H_D = (U_D - U_C)/U_D$):** **`18.48%`** (`95% CI [10.98%, 26.77%]`)
  - **Preregistered Dominance Margin (`@10`):** **`H_D - H_R = +6.38 pp >= 5.0 pp`** (`+7.20 pp` at `@20`: `H_D = 18.66%` vs `H_R = 11.45%`).

### B. Scale Sensitivity (Fixed Inventory, Exhaustive `@10`) & Visibility Trace
- `C`: `6.3811` (`s=0.50`) $\to$ `6.4045` (`s=0.75`) $\to$ `6.3878` (`s=1.00`)
- `D`: `6.3840` (`s=0.50`) $\to$ `6.4057` (`s=0.75`) $\to$ `6.4057` (`s=1.00`)
- `E`: `6.3811` (`s=0.50`) $\to$ `6.4045` (`s=0.75`) $\to$ `6.3878` (`s=1.00`)
- **Crucial Guard Decomposition (`PreGuard 8.1600 - F_all 7.5048 = +0.6552 DCG@10`):** Of the `+1.6043` raw `@10` discovery gap (`G - F_all`), **`40.8%` (`+0.6552`)** sits inside `A123` postings that were **excluded by `RevC` guards** (`24` relevant docs dropped across `12/40` queries: `Q01`, `Q06`, `Q13`, `Q18`, `Q20`, `Q29`, `Q30`, `Q32`, `Q33`, `Q34`, `Q36`, `Q39`), while **`59.2%` (`+0.9491`)** never entered any lexical posting (`low_zero_lexical_overlap`: `F_100 = 5.2307` vs `G = 8.6756`, `-3.4449` raw `@10`!).

### C. Stratum Outcomes (`@10`), Failure Intrusions, & Complementary Joint Sufficiency
- **Per-Stratum (`B` $\to$ `E` vs `F100` / `G`):**
  - `low_zero_lexical_overlap`: `B=4.1049 -> E=4.4278` (`+0.3229` unlock gain) vs `F100=5.2307`, **`G=8.6756`**
  - `high_overlap_distractor`: `B=6.2815 -> E=6.2965` vs `F100=8.7083`, `G=10.1122`
  - `reversed_relational_role`: `A=B=C=D=E=7.0463` vs `F100=7.8257`, `G=8.7552`
  - `polarity_modality`: `B=8.7424 -> E=8.3118` (`-0.4306` unlock penalty!) vs `F100=9.1273`, `G=9.9031`
  - `identifier_cross_notation`: `A=B=C=D=E=9.0958` vs `F100=10.7067`, `G=11.4622`
  - `ordinary_lexical`: `A=B=C=D=E=4.1240` vs `F100=4.7232`, `G=7.1364`
  - `complementary_evidence`: `B=4.7577 -> E=4.7057` vs `F100=5.3118`, `G=6.2543`
- **Distractor Intrusions at `@10` (Arms `B`–`E`):** Identical failures — `5` `contradiction`, `2` `modality_difference`, `5` `role_reversal`, and `12` `scope_difference` distractors (`24` non-relevant typed distractors top-10 across `40` queries).
- **Complementary Joint Sufficiency (`Q37`–`Q40`):** `A–E` all scored `87.5%` component coverage and `75.0%` (`3/4`) joint sufficiency at `@10` and `@20` (missing one required pair slice from top-20 vs `G = 100%`).

---

## 3. Opened BEIR DEV (`10,363` Queries — Strict Per-Corpus -> Non-Quora -> Macro -> Pooled Order)

| Slice (`Queries`, `T4%`) | `A_L0` (`Hit@10` / `Pess nDCG@10`) | `B_RevC` (`Hit@10` / `Pess nDCG@10`) | `C_Unlock` | `D_Always` | `E_BothRel` | Bounded Recall `F100 -> F1000 -> Pre1000` | Unjudged `@10` (`B_RevC`) & `[Pess, Opt]` DCG@10 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`arguana`** (`831`, `0.00%`) | `0.5439` / `0.2575` | `0.5439` / `0.2575` | `0.5439` / `0.2575` | `0.5439` / `0.2575` | `0.5439` / `0.2575` | `0.8652 -> 0.9386 -> 0.9519` | `94.56%` / `[0.2575, 4.5436]` |
| **`scidocs`** (`618`, `89.32%`) | `0.4498` / `0.1349` | `0.4515` / `0.1351` | `0.4515` / `0.1354` | `0.4515` / `0.1349` | `0.4515` / `0.1353` | `0.3614 -> 0.5542 -> 0.5597` | `93.22%` / `[0.3946, 4.5436]` |
| **`trec-covid`** (`30`, `43.33%`) | `1.0000` / `0.5228` | `1.0000` / `0.5287` | `1.0000` / **`0.5380`** | `1.0000` / `0.5272` | `1.0000` / `0.5304` | `0.1129 -> 0.3935 -> 0.4118` | `39.00%` / `[7.2062, 12.2317]` |
| **`quora`** (`8,884`, `62.81%`) | `0.7949` / `0.6361` | `0.8170` / `0.6430` | `0.8172` / `0.6541` | `0.8199` / `0.6443` | `0.8201` / **`0.6564`** | `0.9618 -> 0.9879 -> 0.9925` | `90.13%` / `[0.7570, 4.5436]` |
| **`non_quora_combined`** (`1,479`, `38.20%`) | `0.5139` / `0.2117` | `0.5145` / `0.2118` | `0.5145` / `0.2122` | `0.5145` / `0.2117` | `0.5145` / `0.2120` | `0.6394 -> 0.7669 -> 0.7770` | `92.87%` / `[0.4557, 4.6995]` |
| **`Macro (4 corpora)`** | `0.6972` / `0.3878` | `0.7031` / `0.3911` | `0.7031` / **`0.3963`** | `0.7038` / `0.3910` | `0.7039` / `0.3949` | — | `79.23%` / `[2.1538, 6.4656]` |
| **`Pooled (query-weighted)`** (`10,363`) | `0.7548` / `0.5756` | `0.7738` / `0.5815` | `0.7740` / `0.5910` | `0.7763` / `0.5825` | `0.7765` / `0.5929` | `0.9158 -> 0.9563 -> 0.9618` | `90.52%` / `[0.7140, 4.5658]` |

- **BEIR Macro `@10` Scale Sensitivity (`s in {0.50, 0.75, 1.00}`, Fixed Inventory):** `C`: `2.1889 -> 2.2311 -> 2.2337`; `D`: `2.1491 -> 2.1476 -> 2.1819`; `E`: `2.1635 -> 2.2114 -> 2.3784`.
- **Key Observation:** Even after releasing BOTH `k_lock=8` and `T4` (`E_BothReleased`), **`ArguAna` remained completely flat at `0.5439 Hit@10` (`452/831`)**, and `scidocs`/`trec-covid` showed `+19.3 pp` and `+28.1 pp` candidate recall jumps between bounded depth `100` (`F100`) and depth `1000` (`F1000`), confirming deep-candidate visibility limits rather than ranking-lock constraints.

---

## 4. Resource Telemetry
- **Full `neon_s01_eval.exe` Campaign:** Wall duration `486.12 s`, peak working set `3,368.95 MiB`, peak committed VM `4,419.06 MiB` (driven by dual `idx256`+`idx1024` indexes over `728,594` BEIR docs).
- **Exhaustive `150`-Doc Index:** Index build `8,321.3 us`, raw text `59,825 B`, `FastDocGuardIndex` RAM `150,738 B`; Natural `@10` median latencies: `A = 0.20 us`, `B = 1.90 us`, `C = 2.40 us`, `D = 1.40 us`, `E = 2.00 us`; Fixed-Inventory materialization median `2.50 us`.
- **BEIR Guard Index Build (`s`) / RAM (`MiB`):** `arguana = 1.22 s / 5.18 MiB`, `scidocs = 4.92 s / 14.11 MiB`, `quora = 7.92 s / 31.29 MiB`, `trec-covid = 29.29 s / 73.74 MiB`.
- **Annotation Effort:** Two parallel independent reviewers (`3,600` reviewed pairs each with `1,200` duplicate overlap pairs, pre-S01-execution freeze).

---

## 5. Preregistered Successor Determination

- **Triggered Candidate Branch:** **`S02-A` (Discovery & Alternative Candidate Generation)** (`H_D - H_R = +6.38 pp >= 5.0 pp` at `@10`; `+7.20 pp` at `@20`), **held strictly pending independent review** (`NEON_S02_ALL_BRANCHES_HOLD`).
- **Dual Diagnostic Mandate for Any Future `S02-A` Design:**
  1. Address the **`40.8%`** (`+0.6552 / +1.6043`) `RevC` guard over-exclusion (`24` relevant documents across `12/40` exhaustive queries) cleanly *without* losing semantic identifier/compound safety.
  2. Address the **`59.2%`** (`+0.9491 / +1.6043`) true lexical discovery deficit (concentrated in `low_zero_lexical_overlap` queries where `A123` finds zero conceptual equivalences).
  3. Explicitly anticipate downstream **`S02-D` (Discrimination)** needs (`5` contradiction, `2` modality, `5` role-reversal intrusions remain inside top-10 across all `A`–`E` arms).

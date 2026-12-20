# NEON-STANDALONE · S02-A Closeout Report (Discovery & Admission Research)

**Stage:** `NEON-S02-A` (Information Accessibility — Admission-Loss Investigation + Alternative Discovery Ladder)  
**Authorization:** Owner Directive `2026-11-24` (`NEON_S01_ACCEPTED / NEON_S01_FROZEN / DISCOVERY_DOMINANCE_TRIGGER_MET / NEON_S02_A_DEV_GO / NEON_S02_B_C_D_HOLD / FRESH_QUALIFICATION_HOLD / PHOENIX_INDEPENDENT`)  
**Disposition Proposed:** **`NEON_S02_A_COMPLETE / DISCOVERY_TARGET_EXCEEDED_CPU_ONLY / FROZEN_MEANPOOL_NEURAL_NEGATIVE_RESULT / S02_B_D_NEXT_RECOMMENDED_PENDING_APPROVAL`**  
**Custody Status:** Strictly previously opened `DEVELOPMENT` material only (`0` protected paths touched, `0` Phoenix files modified, `0` S00/S01 frozen artifacts modified, `0` model training, `0` learned rankers, `0` generative paraphrases, `0` adaptive model selection).

---

## Executive Summary

`NEON-S02-A` tested whether the `18.48 pp` normalized discovery headroom (`H_D`) measured in `NEON-S01` (`F_all = 81.52%` of ideal DCG@10) could be recovered by `>= 25%` (`>= +4.62 pp`, lifting candidate-pool oracle DCG@10 to `>= 86.14%`) through principled admission separation (`S02-A1`) and/or alternative frozen discovery channels (`S02-A2`).

**Four decisive findings close `NEON-S02-A`:**

1. **Both mechanisms work, and pure-CPU `CharNgram_3_5_TFIDF` + Revised Admission shatters the developmental target with zero GPU and zero neural weights.**
   - **`Cell A` (`S01` frozen `E / F_all`):** `81.52%` (`[73.23%, 89.02%]`, mean pool `9.82` docs, `H_D = 18.48%`).
   - **`Cell B` (`S02-A1` revised admission alone on `L0 + A123`):**
     - `Admission_HardIdentity_NoOrigCov`: **`87.33%`** (`+5.81 pp [+0.64, +13.16]`, recovers `31.4%` of `H_D`, mean pool `11.78`).
     - `Admission_MultiEntity_AnchorInspectable`: **`89.19%`** (`+7.66 pp [+1.85, +15.49]`, recovers `41.5%` of `H_D`, mean pool `12.38`, `eta = 18.63%`).
   - **`Cell C` (any additional discovery channel + frozen `RevC` admission `StrictRevB + OrigCov`):** **`81.68%` (`+0.16 pp`, `+1` relevant hit across all 40 queries)** for every channel (`CharNgram`, `UltraBERT`, `LFM3`) — proving `OrigCov` (`>= 20%` verbatim original query tokens) is **structurally incompatible** with non-lexical discovery.
   - **`Cell D` (`L0 + A123 + CharNgram_3_5_TFIDF` + Revised Admission — `0.50 ms` median CPU query latency, `0 MiB` VRAM, `1.42 MB` sparse index):**
     - Under `Admission_HardIdentity_NoOrigCov`: **`91.55%`** (`+10.02 pp [+3.09, +18.09]`, **`54.2%`** of `H_D` recovered, `H_D` cut to **`8.45%`**, `+19` relevant = `6` guard-excluded + `13` posting-unreachable) at `k_add = 10`, and **`91.99%`** (`+10.47 pp [+3.25, +18.77]`, **`56.6%`** of `H_D` recovered, `H_D = 8.01%`, `+23` relevant) at `k_add = 20`.
     - Under `Admission_MultiEntity_AnchorInspectable`: **`93.55%`** (`+12.02 pp [+4.88, +20.34]`, **`65.1%`** of `H_D` recovered, `H_D = 6.45%`, `+33` relevant, `eta = 11.50%`) at `k_add = 10`, and **`93.99%`** (`+12.47 pp [+5.23, +20.94]`, **`67.5%`** of `H_D` recovered, `H_D = 6.01%`, `+37` relevant) at `k_add = 20`.
2. **Untrained frozen mean-pooled neural backbones (`UltraBERT-150M` and `LFM3-1.7B-Base`) produce a clear NEGATIVE marginal discovery result beyond lexical `E`.**
   - Standalone (`B = 20`, `GuardOff`), pretrained weights do beat matched random weights (`UltraBERT`: `76.03%` vs `53.49%`; `LFM3`: `73.65%` vs `21.10%`).
   - **However, marginally beyond `E` (`Cell D`)**, neither frozen neural model reliably separates from its matched random-weight control (`UltraBERT_Frozen - RandomInit = -1.56 pp [-5.98, +1.08]` at `k_add = 10`; `LFM3_Frozen - RandomInit = +1.97 pp [-0.49, +6.38]`, CI crosses zero), AND **both lose statistically significantly to pure-CPU `CharNgram_3_5_TFIDF`** (`UltraBERT - CharNgram = -3.38 pp [-8.48, -0.34]`; `LFM3 - CharNgram = -1.79 pp [-3.35, -0.52]`).
   - Root cause identified via authentic-vs-controlled decomposition: untrained mean-pooled embeddings match short synthetic fixtures (`DOC-081..150`) closely (`Q01/DOC-081` #3/#1, `Q06/DOC-089` #1/#1) but suffer severe length/anisotropy collapse on longer authentic workspace excerpts (`DOC-001..080`), where both frozen neural models score *worse* than their own random-weight controls (`UltraBERT`: `64.90%` vs `67.36%`; `LFM3`: `59.03%` vs `61.31%` at `k_add = 20`, vs `CharNgram`: **`70.89%`** / **`76.32%`**).
3. **`S02-A1` proved why `ProtId` and `OrigCov` are fundamentally different guards requiring channel-scoped deployment.**
   - Both revised policies preserved **`0` explicit identity violations** across all `20` RevC compound-ID cases, all `36` legacy It0 cases, and all `40/48` technical/numeric/phrase/semantic It3 cases.
   - However, lifting `OrigCov` on shortened lexical `A2` queries immediately re-exposed `5/8` plain-English `it3_cov_*` shortening-drift cases (`it3_cov_01, 02, 04, 05, 06`) and admitted `+1,713,958` extra unjudged lexical candidates on BEIR `quora` for `+103` known-qrel hits (`~0.006%` known-qrel yield). Therefore, `OrigCov` must remain scoped to `A2` lexical shortening while being lifted on non-shortening surface/semantic channels (`CharNgram`).
4. **The dominant bottleneck has now flipped back from Discovery to Ranking & Semantic Discrimination.**
   - With `H_D` reduced from `18.48%` to `6.01%–8.45%` and semantic distractors (`scope_difference`, `role_reversal`, `contradiction`, `modality_difference`) present inside the enriched pool, candidate-pool oracle headroom is now far smaller than ranking/semantic-selection headroom (`> 22 pp` relative to frozen `E = 69.42%`).

---

## 1. S01 Read-Only Clarification & Pre-Execution Commitments

- **S01 Read-Only Clarification Receipt:** [NEON-S01-READONLY-CLARIFICATION-RECEIPT.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S01-READONLY-CLARIFICATION-RECEIPT.md) + [s01_readonly_clarification.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s01_readonly_clarification.json) (`SHA-256: dbbc64f439d6757f1e271a0c4c254eb4a95654d52b3676cf613a1e257cf28328`) — verified direct paired bootstrap 95% CI on $H_D - H_R = +6.38\text{ pp}$ (`[-3.75 pp, +16.98 pp]`), positive-grade overlap agreement (`grade >= 2`: `10/10 = 100.0%`; union `grade > 0`: `21/33 = 63.64%`, all 12 disagreements `1` vs `0` peripheral), `40/40` nesting monotonicity, and exact `24` guard-excluded `(query, doc)` hits.
- **Preregistered Protocol:** [NEON-S02-A-PROTOCOL.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-A-PROTOCOL.md)
- **Pre-Execution Commitment Manifest:** [NEON-S02-A-COMMITMENT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-A-COMMITMENT-MANIFEST.json) (`SHA-256: 1ed45680e4c86a80e979decd3c60bf12ec536233f89859697faf470d4cf56e1e`), sealed prior to `S02-A1` / `S02-A2` execution.
- **Zero-Semantics Amendment Ledger:** [NEON-S02-A-AMENDMENT-LEDGER.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-A-AMENDMENT-LEDGER.json) (`S02-A-AMD-001`: exact `transformers 5.17.0` `Lfm3Config._rope_type_labels` loader patch matching `extract_lfm3.py` before any LFM3 forward pass executed, plus JSON key rename for verified posting-unreachable count = `45`).

---

## 2. `S02-A1` Guard-Exclusion Mechanism Ledger & Admission-Policy Analysis

Full ledger: [s02a1_guard_exclusion_ledger.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02a1_guard_exclusion_ledger.json).  
Across the sealed `150 x 40` exhaustive corpus (`166` total non-zero qrel pairs: `97` admitted in S01 `E`, `24` guard-excluded, `45` posting-unreachable), `A123 \ L0` produced `491` candidates, of which S01's frozen guard (`StrictRevB + OrigCovMode::RewriteCredit`) rejected `483` (`24` relevant across `12` queries; `459` irrelevant: `451` unrelated, `6` `scope_difference`, `1` `role_reversal`, `1` `modality_difference`).

### 2.1 Exact Classification of All `24` Guard-Excluded Relevant Hits

| Mechanism Category | Exclusion Gate | Count (`/ 24`) | Grades | Source Split (Auth / Ctrl) | Affected Queries & Key Examples |
| :--- | :--- | ---: | :--- | :--- | :--- |
| **`OrigCov` threshold** | `OrigCov` ONLY (passed `StrictRevB`) | **6** (`25.0%`) | `2×G3`, `1×G2`, `3×G1` | `2` / `4` | `Q01` (`DOC-081` G3 rank #1, `DOC-084` G1), `Q06` (`DOC-089` G3 rank #2 — sole gold doc, left S01 `F_all=0`), `Q33` (`DOC-142` G1), `Q36` (`DOC-027` G1, `DOC-030` G2) |
| **Identifier mismatch** | BOTH `ProtId` & `OrigCov` | **11** (`45.8%`) | `2×G2`, `9×G1` | `9` / `2` | Multi-identifier queries: `Q18` (`T4` + `A123`: 4 partial docs), `Q20` (`FastQueryGuardPlan` + `A123` + `M1`: 1 doc), `Q29` (`BM25F` + `V2-01` + `5954cb86`: 6 docs matching `V2.01`) |
| **Exact compound mismatch** | BOTH `ProtId` & `OrigCov` | **6** (`25.0%`) | `1×G2`, `5×G1` | `2` / `4` | Multi-entity queries: `Q34` (`fabrique-runtime-00` + `FF-LFM3-09`: 3 partial docs), `Q30` (`k_lock=8` + `0.50`), `Q32` (`--coverage-floor` + `0.20` vs `0.50`), `Q39` (`Iteration 1` + `0.8194`) |
| **Numeric mismatch** | BOTH `ProtId` & `OrigCov` | **1** (`4.2%`) | `1×G1` | `0` / `1` | `Q13` (`DOC-107`: matches `RevC` + `10`, missing `1`, `3`) |
| **`ProtId` ONLY** | `ProtId` ONLY | **0** (`0.0%`) | — | `0` / `0` | Zero relevant hits passed `OrigCov` while failing `ProtId` |
| **Total** | | **24** (`100%`) | `2×G3, 4×G2, 18×G1` | **13** / **11** | `12` queries: `Q01, Q06, Q13, Q18, Q20, Q29, Q30, Q32, Q33, Q34, Q36, Q39` |

**Key structural takeaway:** Both Grade-3 excluded gold hits (`Q01/DOC-081`, `Q06/DOC-089`) had **zero** missing identifiers and were killed solely by `OrigCov`. All `18` `ProtId`-excluded relevant hits occurred exclusively on **multi-identifier queries (`K >= 2`)** where a document authentically covered one entity but not all query entities simultaneously.

### 2.2 Frozen Safety / Identifier Suite Replays (`104` Cases Total)

Full output: [s02a1_admission_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02a1_admission_results.json).

| Policy | RevC `20`-Case Compound-ID (`8` neg) | Legacy It0 `36`-Case (`28` neg) | Sealed It3 `48`-Case: Explicit ID/Num/Phrase/Sem (`30` neg) | Sealed It3 `48`-Case: Plain-English `it3_cov_*` (`8` neg) |
| :--- | :--- | :--- | :--- | :--- |
| `Admission_RevC_Frozen` | `12/12` pos, **`0` unauth** | `8/8` pos, **`0` unauth** | `10/10` pos, **`0` unauth** | **`0` unauth** |
| `Admission_HardIdentity_NoOrigCov` | `12/12` pos, **`0` unauth** | `8/8` pos, **`0` unauth** | `10/10` pos, **`0` unauth** | **`5` unauth** (`it3_cov_01,02,04,05,06`) |
| `Admission_MultiEntity_AnchorInspectable` | `12/12` pos, **`0` unauth** | `8/8` pos, **`0` unauth** | `10/10` pos, **`0` unauth** | **`5` unauth** (`it3_cov_01,02,04,05,06`) |
| `Admission_GuardOff_Diagnostic` (control) | **`8/8` unauth** (all compound IDs leaked) | **`3` unauth** (`phx_dev_16,29,31`) | `10/10` pos, `0` unauth beyond `L0` | **`5` unauth** (`it3_cov_01,02,04,05,06`) |

- **Zero explicit identity regressions:** Both `Admission_HardIdentity_NoOrigCov` and `Admission_MultiEntity_AnchorInspectable` preserved `0` unauthorized explicit-identifier, numeric, compound, CLI-flag, filename, or semantic-reversal admissions across all `96` non-`it3_cov` safety cases.
- **Honest `OrigCov` trade-off exposed:** Lifting `OrigCov` on shortened lexical `A2` queries immediately admits `5/8` plain-English `A2`-shortening drift cases (`it3_cov_01, 02, 04, 05, 06`), demonstrating that `OrigCov` belongs specifically on `A2` lexical shortening rather than on non-shortening discovery channels.

### 2.3 Bounded Opened BEIR DEV Admission Accounting (`10,363` Queries, `pool_cap = 1024`)

Reported per-corpus FIRST, non-Quora SECOND, macro THIRD, pooled LAST (bounded pool cap `1024`, never claimed as `F_all`):

| Corpus / Aggregate | Queries | `L0` Rel@1000 | `RevC_Frozen` F1000 Rel (`R@1000`, Unj%) | `HardIdentity_NoOrigCov` $\Delta$Rel vs RevC (`AltAdmit` $\Delta$) | `MultiEntity_Anchor` $\Delta$Rel vs RevC (`AltAdmit` $\Delta$) | `GuardOff` $\Delta$Rel vs RevC |
| :--- | ---: | ---: | :--- | :--- | :--- | ---: |
| `arguana` | 831 | 774 | `780` (`0.9386`, `99.92%`) | `+0` (`+366`) | `+0` (`+786`) | `+11` |
| `scidocs` | 618 | 1,598 | `1,682` (`0.5542`, `99.76%`) | `+10` (`+7,941`) | `+10` (`+7,973`) | `+17` |
| `trec-covid` | 30 | 4,798 | `6,289` (`0.3935`, `86.14%`) | `+6` (`+27`) | `+16` (`+59`) | `+291` |
| `quora` | 8,884 | 12,092 | `12,949` (`0.9879`, `99.89%`) | `+103` (`+1,713,958`) | `+103` (`+1,716,361`) | `+131` |
| **Non-Quora Macro `R@1000`** | 1,479 | — | `0.6288` (`F100`: `0.4470`) | `0.6300` (`F100`: `0.4473`) | `0.6302` (`F100`: `0.4474`) | `0.6411` |
| **All-4 Macro `R@1000`** | 10,363 | — | `0.7185` (`F100`: `0.5757`) | `0.7204` (`F100`: `0.5765`) | `0.7205` (`F100`: `0.5765`) | `0.7290` |
| **Pooled Rel (`F1000`, Unj%)** | 10,363 | 19,262 | `21,700` (`99.84%`) | `21,819` (`+119`, `99.86%`) | `21,829` (`+129`, `99.86%`) | `22,150` (`+450`) |

**BEIR Calibration Finding:** Lifting `OrigCov` on `A2` in `quora` admits `1.71M` extra unjudged lexical candidates for only `+103` known-qrel hits (`~0.006%` known-qrel marginal yield), confirming the `it3_cov_*` suite evidence that `OrigCov` should remain active on `A2` lexical shortening. Conversely, `MultiEntity_AnchorInspectable` on `trec-covid` recovers `+10` additional known-qrel hits beyond `HardIdentity_NoOrigCov` (`+16` vs RevC) with only `+32` additional candidates admitted (`31.2%` known-qrel precision!).

---

## 3. `S02-A2` Representation Ladder, `2 × 2` Factorial Isolation, & Matched-Budget Comparison

Full data: [s02a2_representation_manifest.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02a2_representation_manifest.json) and [s02a_campaign_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02a_campaign_results.json).

### 3.1 `2 × 2` Factorial Matrix (`A / B / C / D`) at `k_add = 10` and `k_add = 20`

Target: **`>= 86.14%`** normalized candidate-pool oracle DCG@10 (**`>= +4.62 pp`**, recovering `>= 25%` of S01's `18.48 pp` `H_D`).

| Factorial Cell & Channel | Admission Policy | `k_add` | Mean Pool | Norm Oracle DCG@10 `[95% CI]` | $\Delta$ vs Cell A `[95% CI]` | % of `H_D` Rec. | New Rel (`Guard` / `PostUnr`) | Micro $\eta_i$ (Macro) | Auth `80` / Ctrl `70` |
| :--- | :--- | ---: | ---: | :--- | :--- | ---: | :--- | :--- | :--- |
| **Cell A (`S01 E/F_all`)** | `RevC_Frozen` | 0 | `9.82` | `81.52% [73.23, 89.02]` | `0.00 pp` | `0.0%` | `0` (`0 / 0`) | `—` | `53.15% / 84.21%` |
| **Cell B (`L0+A123`)** | `HardIdentity_NoOrigCov` | 0 | `11.78` | **`87.33%`** `[81.52, 92.42]` | **`+5.81 pp`** `[+0.64, +13.16]` | `31.4%` | `6` (`6 / 0`) | `0.0769` (`0.0439`) | `57.15% / 89.68%` |
| **Cell B (`L0+A123`)** | `MultiEntity_Anchor` | 0 | `12.38` | **`89.19%`** `[84.14, 93.68]` | **`+7.66 pp`** `[+1.85, +15.49]` | `41.5%` | `19` (`19 / 0`) | `0.1863` (`0.1253`) | `61.39% / 92.53%` |
| **Cell B (`L0+A123`)** *(diag)* | `GuardOff_Diagnostic` | 0 | `21.90` | `89.64% [84.37, 94.06]` | `+8.12 pp [+2.31, +15.82]` | `43.9%` | `24` (`24 / 0`) | `0.0497` (`0.0551`) | `63.27% / 93.38%` |
| **Cell C (Any Channel)** | `RevC_Frozen` | 10 / 20 | `9.85` | `81.68% [73.28, 89.10]` | `+0.16 pp [+0.00, +0.49]` | `0.9%` | `1` (`0 / 1`) | `1.0000` (`1.0000`) | `53.55% / 84.21%` |
| **Cell D · `CharNgram_3_5`** | `HardIdentity_NoOrigCov` | 10 | `16.07` | **`91.55%`** `[87.27, 94.98]` | **`+10.02 pp`** `[+3.09, +18.09]` | **`54.2%`** | **`19`** (`6 / 13`) | **`0.0760`** (`0.0829`) | **`68.40% / 93.59%`** |
| **Cell D · `CharNgram_3_5`** | `HardIdentity_NoOrigCov` | 20 | `19.85` | **`91.99%`** `[87.82, 95.40]` | **`+10.47 pp`** `[+3.25, +18.77]` | **`56.6%`** | **`23`** (`6 / 17`) | **`0.0574`** (`0.0654`) | **`70.89% / 93.59%`** |
| **Cell D · `UltraBERT_Frozen`** | `HardIdentity_NoOrigCov` | 10 | `16.07` | `88.17% [82.27, 93.12]` | `+6.65 pp [+1.01, +14.33]` | `36.0%` | `10` (`6 / 4`) | `0.0400` (`0.0469`) | `63.03% / 90.27%` |
| **Cell D · `UltraBERT_Random`** | `HardIdentity_NoOrigCov` | 10 | `16.07` | `89.72% [85.38, 93.35]` | `+8.20 pp [+1.52, +16.22]` | `44.4%` | `10` (`6 / 4`) | `0.0400` (`0.0505`) | `63.36% / 92.04%` |
| **Cell D · `LFM3_1.7B_Frozen`** | `HardIdentity_NoOrigCov` | 10 | `16.07` | `89.75% [85.37, 93.44]` | `+8.23 pp [+1.27, +16.69]` | `44.5%` | `10` (`6 / 4`) | `0.0400` (`0.0491`) | `59.03% / 92.41%` |
| **Cell D · `LFM3_1.7B_Random`** | `HardIdentity_NoOrigCov` | 10 | `16.07` | `87.78% [81.84, 92.87]` | `+6.26 pp [+0.92, +13.65]` | `33.9%` | `9` (`6 / 3`) | `0.0360` (`0.0471`) | `59.76% / 89.68%` |
| **Cell D · `CharNgram_3_5`** | `MultiEntity_Anchor` | 10 | `17.00` | **`93.55%`** `[90.87, 96.04]` | **`+12.02 pp`** `[+4.88, +20.34]` | **`65.1%`** | **`33`** (`19 / 14`) | **`0.1150`** (`0.1300`) | **`73.83% / 96.44%`** |
| **Cell D · `CharNgram_3_5`** | `MultiEntity_Anchor` | 20 | `20.77` | **`93.99%`** `[91.40, 96.41]` | **`+12.47 pp`** `[+5.23, +20.94]` | **`67.5%`** | **`37`** (`19 / 18`) | **`0.0845`** (`0.1157`) | **`76.32% / 96.44%`** |
| **Cell D · `UltraBERT_Frozen`** | `MultiEntity_Anchor` | 20 | `20.77` | `90.54% [85.30, 94.89]` | `+9.02 pp [+2.93, +16.92]` | `48.8%` | `26` (`19 / 7`) | `0.0594` (`0.0965`) | `70.33% / 93.12%` |
| **Cell D · `UltraBERT_Random`** | `MultiEntity_Anchor` | 20 | `20.77` | `91.93% [89.00, 94.73]` | `+10.41 pp [+3.51, +18.53]` | `56.3%` | `25` (`19 / 6`) | `0.0571` (`0.0958`) | `72.78% / 94.88%` |
| **Cell D · `LFM3_1.7B_Frozen`** | `MultiEntity_Anchor` | 20 | `20.77` | `91.75% [88.73, 94.54]` | `+10.23 pp [+3.14, +18.69]` | `55.4%` | `24` (`19 / 5`) | `0.0548` (`0.0939`) | `64.45% / 95.25%` |
| **Cell D · `LFM3_1.7B_Random`** | `MultiEntity_Anchor` | 20 | `20.77` | `90.08% [84.93, 94.32]` | `+8.55 pp [+2.74, +16.27]` | `46.3%` | `24` (`19 / 5`) | `0.0548` (`0.0941`) | `66.73% / 92.53%` |
| **Cell D · `CharNgram_3_5`** *(diag)* | `GuardOff_Diagnostic` | 20 | `41.90` | `98.08% [96.35, 99.46]` | `+16.56 pp [+9.27, +25.09]` | `89.6%` | `59` (`24 / 35`) | `0.0460` (`0.0526`) | `88.06% / 98.69%` |

*(LFM3 single-layer diagnostics under `HardIdentity_NoOrigCov` at `k_add=20`: `L14_Mean = 89.75%`, `L15_Mean = 90.14%` [`+13` rel], `L15_LastTok = 87.88%` [`+9` rel]; dual-backbone `UltraBERT+LFM3 RRF` = `89.96%` [`+11` rel] — all still below pure-CPU `CharNgram_3_5_TFIDF` at `91.99%` [`+23` rel].)*

### 3.2 Direct Paired Bootstrap 95% CIs: Frozen Neural vs Controls (`HardIdentity_NoOrigCov` & `MultiEntity_Anchor`)

| Paired Comparison | `k_add = 10` (`pp` `[95% CI]`) | `k_add = 20` (`pp` `[95% CI]`) | Statistical Verdict |
| :--- | :--- | :--- | :--- |
| `UltraBERT_Frozen − UltraBERT_RandomInit` | **`-1.56 pp`** `[-5.98, +1.08]` | **`-1.39 pp`** `[-5.98, +1.66]` | **FAILS control** (negative point estimate, CI spans 0) |
| `LFM3_1.7B_Frozen − LFM3_1.7B_RandomInit` | `+1.97 pp [-0.49, +6.38]` | `+1.68 pp [-0.98, +6.24]` | **Inconclusive** (CI crosses 0; worse on authentic `80`) |
| `UltraBERT_Frozen − CharNgram_3_5_TFIDF` | **`-3.38 pp`** `[-8.48, -0.34]` | **`-3.45 pp`** `[-8.96, -0.01]` | **`CharNgram` wins significantly** (CI strictly `< 0`) |
| `LFM3_1.7B_Frozen − CharNgram_3_5_TFIDF` | **`-1.79 pp`** `[-3.35, -0.52]` | **`-2.24 pp`** `[-4.00, -0.73]` | **`CharNgram` wins significantly** (CI strictly `< 0`) |
| `LFM3_1.7B_Frozen − UltraBERT_Frozen` | `+1.58 pp [-1.08, +6.25]` | `+1.21 pp [-1.89, +6.04]` | Indistinguishable (CI crosses 0) |

### 3.3 Strict Matched Total Unique-Candidate Budgets (`B in {20, 40, 60}`)

| Regime & Channel | `B = 20` Norm Oracle@10 (Mean Pool) | `B = 40` Norm Oracle@10 (Mean Pool) | `B = 60` Norm Oracle@10 (Mean Pool) |
| :--- | :--- | :--- | :--- |
| **Standalone (`GuardOff`) · `CharNgram_3_5_TFIDF`** | **`94.44%`** (`20.0`) | **`97.60%`** (`40.0`) | **`98.46%`** (`60.0`) |
| **Standalone (`GuardOff`) · `UltraBERT_150M_Frozen`** | `76.03%` (`20.0`) | `85.83%` (`40.0`) | `89.66%` (`60.0`) |
| **Standalone (`GuardOff`) · `UltraBERT_150M_RandomInit`** | `53.49%` (`20.0`) | `61.96%` (`40.0`) | `73.75%` (`60.0`) |
| **Standalone (`GuardOff`) · `LFM3_1.7B_Frozen`** | `73.65%` (`20.0`) | `77.17%` (`40.0`) | `83.50%` (`60.0`) |
| **Standalone (`GuardOff`) · `LFM3_1.7B_RandomInit`** | `21.10%` (`20.0`) | `30.29%` (`40.0`) | `61.49%` (`60.0`) |
| **Augmented (`HardIdentity`) · `E + CharNgram`** (`alloc 10/20/20`) | **`90.77%`** (`13.65`, `+9.25 pp`) | **`91.99%`** (`19.50`, `+10.47 pp`) | **`91.99%`** (`19.85`, `+10.47 pp`) |
| **Augmented (`HardIdentity`) · `E + UltraBERT_Frozen`** | `87.37%` (`13.65`, `+5.85 pp`) | `88.54%` (`19.50`, `+7.02 pp`) | `88.54%` (`19.85`, `+7.02 pp`) |
| **Augmented (`HardIdentity`) · `E + LFM3_Frozen`** | `88.92%` (`13.65`, `+7.40 pp`) | `89.75%` (`19.50`, `+8.23 pp`) | `89.75%` (`19.85`, `+8.23 pp`) |
| **Augmented (`MultiEntity`) · `E + CharNgram`** (`alloc 10/20/20`) | **`92.77%`** (`14.55`, `+11.25 pp`) | **`93.99%`** (`20.42`, `+12.47 pp`) | **`93.99%`** (`20.78`, `+12.47 pp`) |

---

## 4. Stratum Breakdown, Unique Recovery Overlap, Complementary Evidence, & Distractor Burden

### 4.1 All `7` Query Strata (Normalized Oracle DCG@10 at `k_add = 20`)

| Query Stratum (`n`) | Cell A (`S01`) | Cell B (`HardId`) | `CharNgram` (`HardId`) | `CharNgram` (`MultiEnt`) | `UltraBERT_Froz` (`HardId`) | `LFM3_Froz` (`HardId`) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `low_zero_lexical_overlap` (8) | `59.15%` | `83.39%` | **`98.27%`** | **`98.27%`** | `85.19%` | `94.56%` |
| `high_overlap_distractor` (6) | `88.36%` | `88.36%` | `88.36%` | `88.36%` | `88.36%` | `88.36%` |
| `reversed_relational_role` (6) | `89.49%` | `89.49%` | `92.10%` | **`95.59%`** | `90.72%` | `90.72%` |
| `polarity_modality` (6) | `91.36%` | `91.36%` | **`96.30%`** | **`96.30%`** | `92.06%` | `91.36%` |
| `identifier_cross_notation` (6) | `95.24%` | `95.24%` | `95.24%` | **`97.42%`** | `95.24%` | `95.24%` |
| `ordinary_lexical` (4) | `63.79%` | `73.42%` | `76.35%` | **`87.84%`** | `79.04%` | `73.42%` |
| `complementary_evidence` (4) | `86.44%` | `86.44%` | **`89.01%`** | **`89.01%`** | `86.44%` | `86.44%` |

- **Complementary evidence (`Q37–Q40`):** Joint full component sufficiency remains **`3/4`** (`mean_comp_cov = 0.88`) across all channels at `k_add <= 20`. `Q37`'s missing component (`DOC-143`, Grade 2) was ranked `#72` by `CharNgram`, `#40` by `UltraBERT_Frozen`, and `#71` by `LFM3_Frozen`, leaving multi-hop/complementary assembly an open `S02-C` question.
- **Unique relevant recovery across real channels (`k_add = 20`, `MultiEntity` / `HardIdentity`):**
  - Out of `69` S01-missing relevant pairs (`24` guard-excluded + `45` posting-unreachable), the union of real channels recovered `24/69` (`HardIdentity`) / `38/69` (`MultiEntity`).
  - **`CharNgram_3_5_TFIDF` uniquely recovered `10` relevant pairs** missed by every other real channel (`Q04:DOC-074`, `Q05:DOC-009/012/021/066`, `Q17:DOC-095`, `Q23:DOC-049/143`, `Q37:DOC-048/049`).
  - **`UltraBERT_150M_Frozen` uniquely recovered `1` Grade-1 pair** (`Q33:DOC-073`).
  - **`LFM3_1.7B_Frozen` uniquely recovered `0` pairs** not already found by `CharNgram` or `UltraBERT`.

### 4.2 Semantic Distractor Burden & Explicit Identity-Constraint Audit

| Pool Configuration (`k_add = 20`) | `role_reversal` | `contradiction` | `modality_difference` | `scope_difference` | Non-Hard-Identity Docs Added |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **Cell A (`S01 E`)** | `5` | `10` | `2` | `13` | `0` |
| **Cell B (`HardIdentity`)** | `6` (`+1`) | `10` (`+0`) | `2` (`+0`) | `15` (`+2`) | **`0`** |
| **Cell B (`MultiEntity`)** | `6` (`+1`) | `10` (`+0`) | `2` (`+0`) | `17` (`+4`) | `24` *(tagged `partial_inspectable`)* |
| **Cell D · `CharNgram` (`HardIdentity`)** | `6` (`+1`) | `10` (`+0`) | `2` (`+0`) | `20` (`+7`) | **`0`** |
| **Cell D · `CharNgram` (`MultiEntity`)** | `6` (`+1`) | `10` (`+0`) | `2` (`+0`) | `25` (`+12`) | `46` *(tagged `partial_inspectable`)* |
| **Cell D · `CharNgram` (`GuardOff`, diag)** | `6` (`+1`) | `11` (`+1`) | `3` (`+1`) | `32` (`+19`) | **`905`** *(unacceptable identity loss)* |

**Explicit Non-Claim Verification:** Adding `CharNgram` + revised admission brings high-value relevant evidence into the candidate pool, **and simultaneously increases `scope_difference` distractors (`13 -> 20..25`) alongside the `10` `contradiction` and `6` `role_reversal` distractors already present**. Candidate accessibility does NOT solve semantic discrimination — it hands downstream ranking (`S02-B`) and semantic verification (`S02-D`) a high-recall (`91.6–94.0%`), compact (`16–21` doc) inspectable pool.

---

## 5. Resource Frontier (NVIDIA GeForce RTX 3080 & Host CPU)

| Channel | Device | Offline Doc Encode (`150` docs) | Query Latency Median / p95 / p99 | Peak GPU VRAM Allocated | Index Storage Bytes (`150` docs) | Truncated Docs |
| :--- | :--- | ---: | :--- | ---: | ---: | ---: |
| **`CharNgram_3_5_TFIDF`** | CPU | **`194.7 ms`** | **`0.50 / 0.90 / 1.38 ms`** | **`0.0 MiB`** | `1.42 MB` (`1,415,143 B` sparse) | `0` |
| `UltraBERT_150M_Frozen` | RTX 3080 (BF16) | `756.3 ms` | GPU: `58.86 / 87.10 / 120.11 ms`<br>CPU: `58.54 / 77.05 / 104.57 ms` | `514.57 MiB` | `460.8 KB` (`460,800 B` FP32) | `0` |
| `UltraBERT_150M_RandomInit` | RTX 3080 (BF16) | `845.5 ms` | GPU: `52.89 / 66.34 / 74.40 ms` | `513.94 MiB` | `460.8 KB` (`460,800 B` FP32) | `0` |
| `LFM3_1.7B_Frozen` (`L14+L15`) | RTX 3080 (BF16) | `2,779.2 ms` | GPU: `90.30 / 122.88 / 136.34 ms` | `3,556.72 MiB` | `2.46 MB` (`2,457,600 B` dual FP32) | `0` |
| `LFM3_1.7B_RandomInit` (`L14+L15`) | RTX 3080 (BF16) | `2,740.6 ms` | GPU: `84.28 / 95.36 / 96.06 ms` | `3,556.72 MiB` | `2.46 MB` (`2,457,600 B` dual FP32) | `0` |

*(Host process RSS helper returned `0.0` due to 64-bit Windows `HANDLE` `ctypes` return-type truncation in `GetCurrentProcess()`; recorded honestly as uncaptured rather than approximated. Exact CUDA allocated/reserved memory and `nvidia-smi` telemetry are preserved in [s02a2_representation_manifest.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02a2_representation_manifest.json).)*

**Pareto Dominance:** `CharNgram_3_5_TFIDF` strictly Pareto-dominates both untrained frozen neural models on **both** discovery quality (`+1.79` to `+3.45 pp`, statistically significant) **and** efficiency (`~118×–181×` lower query latency, `0 MiB` VRAM, CPU-only).

---

## 6. Updated Normalized Headroom Decomposition & Recommended Next Direction

| Metric (Exhaustive `150 × 40`, `@10`) | `NEON-S01` (`Cell A`) | `NEON-S02-A` (`CharNgram + HardId, k10`) | `NEON-S02-A` (`CharNgram + MultiEnt, k20`) |
| :--- | ---: | ---: | ---: |
| Frozen `E` Realized Capability | `69.42%` | `69.42%` *(unreranked baseline)* | `69.42%` *(unreranked baseline)* |
| Admitted Candidate-Pool Oracle Capability | `81.52%` | **`91.55%`** (`+10.02 pp`) | **`93.99%`** (`+12.47 pp`) |
| **Remaining Discovery Headroom (`H_D`)** | **`18.48%`** | **`8.45%`** (`-54.2%`) | **`6.01%`** (`-67.5%`) |
| **Available Ranking + Semantic Headroom (`H_R`)** | `12.10%` | **`22.13%`** | **`24.57%`** |

### Recommendation (STOPPED at `S02-A` Closeout — Pending Owner Authorization)
1. **ACCEPT and FREEZE `NEON-S02-A`:** The `>= 25%` (`+4.62 pp`) discovery recovery target was **more than doubled** (`54.2%–67.5%` recovered) by pure-CPU `CharNgram_3_5_TFIDF` + channel-scoped `S02-A1` admission (keeping `OrigCov` on `A2` lexical shortening, enforcing `StrictRevB` for hard acceptance, and using `MultiEntity_AnchorInspectable` strictly as a tagged inspection-eligibility tier).
2. **DO NOT invest in untrained frozen mean-pooled `UltraBERT-150M` or `LFM3-1.7B-Base` bi-encoder retrieval** (logged in [NEON-S02-A-NEGATIVE-DATA-ADDITIONS.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-A-NEGATIVE-DATA-ADDITIONS.md)); if dense semantic discovery is revisited later, it requires either a genuine retrieval-pretrained encoder or passage-level/late-interaction representation that avoids mean-pool length collapse.
3. **Recommended Next Stage (`GO` only upon owner authorization):** Transition to **`S02-B` (Ranking & Cross-Channel Score Calibration) + `S02-D` (Semantic Discrimination — Role/Polarity/Modality/Scope Verification)** over the frozen `16–21`-document `L0 + A123 + CharNgram` inspectable pool, where `22.1–24.6 pp` of realized ranking/semantic headroom now sits ready to be converted into actual top-10 accuracy (and where frozen `UltraBERT` / `LFM3` cross-attention or pairwise interaction mechanisms can be tested specifically for semantic discrimination rather than mean-pooled bi-encoder recall).

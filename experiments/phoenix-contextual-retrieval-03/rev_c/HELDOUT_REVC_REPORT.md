# Phoenix Contextual Retrieval — `It3_RevC` Final Preregistered `HELD_OUT` Confirmation Report

**Primary Candidate:** `It3_RevC_FastLazy_StrictRevC_T4IdfCov085`  
**Incumbent:** Unchanged `L0_literal` / `phoenix-lexical-qps V2.01`  
**Fixed Non-Selectable Diagnostic:** Validated Iteration 2 `T0_Ref_It2_RevB_Raw30.522`  
**Verdict:** **ALL 6 / 6 PREREGISTERED CRITERIA PASSED (`C1`–`C6`) — Bounded `HELD_OUT` Replication Established Under Question A.**  
**Partition Status:** **THIS BEIR `HELD_OUT` POPULATION (`buckets 80..99`, `3,539` judged queries) IS NOW PERMANENTLY CONSUMED FOR THE QPS LINEAGE.** No post-HELD_OUT tuning or re-selection was performed. `phoenix-native/` and all earlier frozen candidates remain untouched.

---

## 1. Preregistered Criteria Verdict (Question A)

**Question A:** *Does `It3_RevC` reproduce the previously validated short-query retrieval improvement while preserving exact guarded merge behavior and eliminating the long-document Stage 3 performance regression?*

| Criterion | Definition | Primary `It3_RevC` Result | Verdict |
|---|---|---|:-:|
| **C1** | Positive pooled net relevant `@10` vs. `L0` (`> 0`) | **`+67`** (`72` recovered, `5` displaced; Quora `+63`, Non-Quora `+4`) | **PASS** |
| **C2** | Positive pooled net relevant `@100` vs. `L0` (`> 0`) | **`+87`** (`95` recovered, `8` displaced; Quora `+82`, Non-Quora `+5`) | **PASS** |
| **C3** | Positive pooled `Hit@10` improvement vs. `L0` (`> 0`) | **`+0.016106`** (`0.74569 -> 0.76180`, `+1.61 pp`) | **PASS** |
| **C4** | Non-negative combined net relevant `@10` and `@100` across `arguana`, `trec-covid`, `scidocs` | **Non-Quora `@10 = +4`, `@100 = +5`** (`arguana +0/+0`, `trec-covid +2/+5`, `scidocs +2/+0`) | **PASS** |
| **C5** | Zero fast-vs-naive `RevC` mismatches on `HELD_OUT` & Stage 3 `Lazy100` median `< 100 us` per triggered corpus | **`0 / 3,539` mismatches** (`Eager=0, Lazy100=0, Lazy10=0`); max triggered Stage 3 median **`22.2 us`** (`arguana: N/A`, `quora: 16.7 us`, `trec-covid: 22.2 us`, `scidocs: 13.0 us`) | **PASS** |
| **C6** | Zero regressions on pinned 20-case `RevC`, 48-case `It3`, and 36-case `It0` safety suites *(does not establish unseen semantic safety)* | `20/20` (par_mis=0); `48-case`: `0` unauth, `10/10` pos (par_mis=0); `36-case`: `0` unauth, `8/8` allow (par_mis=0) | **PASS** |

---

## 2. Mandatory Per-Corpus, Quora-Separated, Non-Quora, Pooled, and Macro Results (`3,539` Judged `HELD_OUT` Queries)

Zero query or normalized-text overlap was verified against BOTH `DEVELOPMENT` and `VALIDATION` prior to evaluation (`arguana: 280`, `quora: 3,057`, `trec-covid: 11`, `scidocs: 191`; total `3,539` judged positive queries).

### 2A. Retrieval Quality, Recoveries, Displacements, and Qrel-Nonpositive Admissions

| Slice (`n`) | Arm | Triggered (`%`) | `Hit@10` (`Δ`) | `Recall@32` | `Recall@100` (`Δ`) | `MRR@10` (`Δ`) | Net `@10` (`rec/disp`) | `qnp@10` | Net `@100` (`rec/disp`) | `qnp@100` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`arguana` (`n=280`)** | `L0_literal` | `0` (`0.0%`) | `0.59286` | `0.76429` | `0.84286` | `0.18231` | `0` | `0` | `0` | `0` |
| | **`It3_RevC` (Primary)** | **`0` (`0.0%`)** | **`0.59286` (`+0.00000`)** | **`0.76429`** | **`0.84286` (`+0.00000`)** | **`0.18231` (`+0.00000`)** | **`+0` (`0/0`)** | **`0`** | **`+0` (`0/0`)** | **`0`** |
| | *`T0_Ref` (Diag)* | *`0` (`0.0%`)* | *`0.59286`* | *`0.76429`* | *`0.84286`* | *`0.18231`* | *`+0` (`0/0`)* | *`0`* | *`+0` (`0/0`)* | *`0`* |
| **`trec-covid` (`n=11`)** * | `L0_literal` | `0` (`0.0%`) | `1.00000` | `0.03770` | `0.08647` | `0.85390` | `0` | `0` | `0` | `0` |
| | **`It3_RevC` (Primary)** | **`6` (`54.5%`)** | **`1.00000` (`+0.00000`)** | **`0.03784`** | **`0.08815` (`+0.00168`)** | **`0.85390` (`+0.00000`)** | **`+2` (`2/0`)** | **`0`** | **`+5` (`6/1`)** | **`33`** |
| | *`T0_Ref` (Diag)* | *`6` (`54.5%`)* | *`1.00000`* | *`0.03784`* | *`0.08837`* | *`0.85390`* | *`+2` (`2/0`)* | *`0`* | *`+6` (`7/1`)* | *`47`* |
| **`scidocs` (`n=191`)** * | `L0_literal` | `0` (`0.0%`) | `0.36126` | `0.19154` | `0.27548` | `0.20274` | `0` | `0` | `0` | `0` |
| | **`It3_RevC` (Primary)** | **`173` (`90.6%`)** | **`0.36649` (`+0.00524`)** | **`0.19154`** | **`0.27548` (`+0.00000`)** | **`0.20332` (`+0.00058`)** | **`+2` (`2/0`)** | **`5`** | **`+0` (`2/2`)** | **`95`** |
| | *`T0_Ref` (Diag)* | *`167` (`87.4%`)* | *`0.36649`* | *`0.19154`* | *`0.27443`* | *`0.20332`* | *`+2` (`2/0`)* | *`6`* | *`-1` (`2/3`)* | *`87`* |
| **Non-Quora Combined (`n=482`)** | `L0_literal` | `0` (`0.0%`) | `0.51037` | `0.52074` | `0.60076` | `0.20573` | `0` | `0` | `0` | `0` |
| | **`It3_RevC` (Primary)** | **`179` (`37.1%`)** | **`0.51245` (`+0.00207`)** | **`0.52075`** | **`0.60080` (`+0.00004`)** | **`0.20596` (`+0.00023`)** | **`+4` (`4/0`)** | **`5`** | **`+5` (`8/3`)** | **`128`** |
| | *`T0_Ref` (Diag)* | *`173` (`35.9%`)* | *`0.51245`* | *`0.52075`* | *`0.60039`* | *`0.20596`* | *`+4` (`4/0`)* | *`6`* | *`+5` (`9/4`)* | *`134`* |
| **`quora` Only (`n=3,057`)** | `L0_literal` | `0` (`0.0%`) | `0.78279` | `0.80682` | `0.86598` | `0.63106` | `0` | `0` | `0` | `0` |
| | **`It3_RevC` (Primary)** | **`1,920` (`62.8%`)** | **`0.80111` (`+0.01832`)** | **`0.82811`** | **`0.88402` (`+0.01805`)** | **`0.63309` (`+0.00203`)** | **`+63` (`68/5`)** | **`257`** | **`+82` (`87/5`)** | **`2,800`** |
| | *`T0_Ref` (Diag)* | *`1,573` (`51.5%`)* | *`0.80275`* | *`0.82854`* | *`0.88416`* | *`0.63326`* | *`+70` (`75/5`)* | *`275`* | *`+85` (`90/5`)* | *`3,514`* |
| **Pooled Micro (`n=3,539`)** | `L0_literal` | `0` (`0.0%`) | `0.74569` | `0.76786` | `0.82986` | `0.57313` | `0` | `0` | `0` | `0` |
| | **`It3_RevC` (Primary)** | **`2,099` (`59.3%`)** | **`0.76180` (`+0.01611`)** | **`0.78625`** | **`0.84545` (`+0.01559`)** | **`0.57491` (`+0.00178`)** | **`+67` (`72/5`)** | **`262`** | **`+87` (`95/8`)** | **`2,928`** |
| | *`T0_Ref` (Diag)* | *`1,746` (`49.3%`)* | *`0.76321`* | *`0.78662`* | *`0.84551`* | *`0.57507`* | *`+74` (`79/5`)* | *`281`* | *`+90` (`99/9`)* | *`3,648`* |
| **Macro Across 4 Corpora** | `L0_literal` | `0.00%` | `0.68423` | `0.45008` | `0.51770` | `0.46750` | `0.00 / c` | — | `0.00 / c` | — |
| | **`It3_RevC` (Primary)** | **`51.98%`** | **`0.69012` (`+0.00589`)** | **`0.45544`** | **`0.52263` (`+0.00493`)** | **`0.46815` (`+0.00065`)** | **`+16.75 / c`** | — | **`+21.75 / c`** | — |
| | *`T0_Ref` (Diag)* | *`48.36%`* | *`0.69052`* | *`0.45555`* | *`0.52245`* | *`0.46820`* | *`+18.50 / c`* | — | *`+22.50 / c`* | — |

*\*Small-sample uncertainty note:* `trec-covid` has only **`n = 11`** HELD_OUT queries (`6` triggered; `+2 @10`, `+5 @100`), so per-corpus TREC-COVID point estimates have wide sampling variance. `scidocs` has **`n = 191`** queries (`+2 @10`, `+0 @100` from `2` recovered / `2` displaced), indicating modest positive `@10` signal with neutral `@100`. Consistent with `DEVELOPMENT` and `VALIDATION`, the vast majority of pooled volume (`63 / 67` net `@10` = `94.0%`, `82 / 87` net `@100` = `94.3%`) comes from short-query `quora` (`n = 3,057`).

*Non-selectable diagnostic note (`T0_Ref`):* Compared to fixed non-selectable `T0_Ref` (`< 30.522`), primary `It3_RevC` (`top1_idf_cov < 0.85`) achieved lower contamination (`-19 qnp@10`: `262` vs `281`; **`-720 qnp@100`**: `2,928` vs `3,648`, `-19.7%`), avoided `T0_Ref`'s `-1` net `@100` dip on `scidocs` (`+0` vs `-1`), matched non-Quora net `@10` (`+4`) and `@100` (`+5`), and traded `-7` Quora net `@10` (`+63` vs `+70`). `T0_Ref` is strictly diagnostic and does not replace the primary arm.

---

### 2B. End-to-End Latency, Stage 3 Latency on Triggered Queries, Parity, and Guard Telemetry

| Corpus (`n`) | `L0_literal` Total Med / p95 / p99 (`us`) | **`It3_RevC` Total** Med / p95 / p99 (`us`) | Stage 3 Triggered Status | Stage 3 Naive Med / p95 / p99 (`us`) | **Stage 3 `Lazy100`** Med / p95 / p99 (`us`) | `Lazy100` Speedup (Med / p99) | Fast-vs-Naive Parity (`E / L100 / L10`) | Guard Checked / Rejected (`prot / cov`) / `q_prot` / Fallbacks (`q / calls`) |
|---|---:|---:|---|---:|---:|---:|---:|---:|
| `arguana` (280) | `5,639 / 6,521 / 7,041` | **`5,639 / 6,521 / 7,041`** | **N/A (0 triggered)** | N/A | **N/A** | N/A | **`0 / 0 / 0`** | `0 / 0 (0 / 0) / 0 / 0 (0)` |
| `quora` (3,057) | `18,692 / 40,382 / 63,009` | **`20,054 / 43,496 / 69,845`** | Applicable (`1,920` q) | `386.5 / 646.6 / 942.5` | **`16.7 / 24.2 / 45.1`** | **`23.1x / 20.9x`** | **`0 / 0 / 0`** | `4,487 / 428 (227 / 201) / 140 / 4 (74)` |
| `trec-covid` (11) | `18,304 / 22,318 / 22,318` | **`23,948 / 48,028 / 48,028`** | Applicable (`6` q) | `5,537.7 / 8,771.6 / 8,771.6` | **`22.2 / 28.8 / 28.8`** | **`249.4x / 304.6x`** | **`0 / 0 / 0`** | `48 / 2 (2 / 0) / 4 / 0 (0)` |
| `scidocs` (191) | `1,508 / 2,576 / 2,702` | **`2,170 / 3,278 / 4,143`** | Applicable (`173` q) | `4,066.3 / 6,143.3 / 7,250.7` | **`13.0 / 21.3 / 30.1`** | **`312.8x / 240.9x`** | **`0 / 0 / 0`** | `148 / 26 (26 / 0) / 13 / 0 (0)` |
| **Non-Quora (482)** | `4,958 / 6,543 / 18,304` | **`4,958 / 6,543 / 23,948`** | `179` triggered | — | — | — | **`0 / 0 / 0`** | `196 / 28 (28 / 0) / 17 / 0 (0)` |
| **Pooled (3,539)** | `17,126 / 38,505 / 61,041` | **`18,264 / 42,432 / 68,204`** | `2,099` triggered | — | — | — | **`0 / 0 / 0`** | `4,683 / 456 (255 / 201) / 157 / 4 (74)` |

- **Protected-ID & Guard Behavior on `HELD_OUT`:** Across `2,099` triggered queries, `157` contained protected identifiers/compounds; `FastQueryGuardPlan` evaluated `4,683` alternate candidates and rejected `456` (`9.74%`: `255` by protected-ID/compound guard, `201` by `OrigCov` floor), invoking streaming compound-span fallback on only `4 / 2,099` triggered queries (`74 / 4,683 = 1.58%` of checked candidates, all on `quora`; `0` fallbacks on `trec-covid` and `scidocs`).

---

## 3. Claim Ceiling & Preserved Operational Constraints

### What This Passing Result Establishes
- **Bounded `HELD_OUT` replication of the QPS V2.01 + CPU alternate-query composition under Question A:** Frozen `It3_RevC` reproduces positive short-query retrieval gains (`+67` pooled net `@10`, `+87` pooled net `@100`, `+1.61 pp` `Hit@10`, non-negative non-Quora `+4 @10 / +5 @100`) on an unopened `HELD_OUT` partition while maintaining **`0 / 3,539` fast-vs-naive ranking parity** and eliminating the Stage 3 scanning bottleneck (`13.0–22.2 us` median, `23x–313x` speedup on BEIR; `17.9–21.3 us` median, `2,052x–2,890x` speedup on real multi-page Phoenix/Bonsai records).

### What This Result Explicitly Does NOT Establish
- **Does NOT establish** improved long-paragraph `arguana` retrieval (`0.0%` triggered, `+0 / +0`).
- **Does NOT establish** corpus-independent triggering (`top1_idf_cov < 0.85` is invariant only to positive multiplicative BM25F score rescaling).
- **Does NOT establish** document-level role or polarity entailment (`12/12` matched-token reversals are admitted at retrieval; downstream verification carries semantic commitment).
- **Does NOT establish** complete semantic relevance or factual support.
- **Does NOT establish** production reliability under all corpus sizes.
- **Does NOT authorize** modifying `phoenix-native/`.

### Preserved Operational Constraints
1. **Real-Document Guard RAM:** `~23.6%–27.5%` of raw corpus text size on genuine multi-page Phoenix/Bonsai records (`5.42 MB` for `19.67 MB` prose; `8.47 MB` for `35.86 MB` prose+Rust).
2. **Incumbent Per-Document Segment Cap:** Unchanged `QpsBuilder` caps single documents at `u16` line segments (`SegmentIdOverflow` on monolithic `>65,535`-line dumps).
3. **Streaming Compound-Span Fallback:** Invoked on `1.58%` of checked candidates on BEIR `HELD_OUT` and `2.5%–5.7%` on real Phoenix/Bonsai multi-page corpora (`<= 289 us` p99 on `4–256 KB` records).

---

## 4. Immutable Execution Archive & SHA-256 Lineage

| Artifact | Path | SHA-256 |
|---|---|---|
| Preregistration Record | `experiments/phoenix-contextual-retrieval-03/rev_c/HELDOUT_PREREGISTRATION.json` | `75ee7ff142aa1a0ae21114f43dbb474c41eaad1bf486d34d726e05e504d2a041` |
| Compiled Frozen Binary *(Pre = Post Run)* | `D:\cargo-targets\phoenix-contextual-retrieval-00-probe\release\it3_revc_heldout_eval.exe` | `47280ddfe81cb5b0a2d55133917490974332cb6bb337f30165995563ef746529` |
| Execution Receipt | `experiments/phoenix-contextual-retrieval-03/rev_c/HELDOUT_EXECUTION_RECEIPT.json` | `4b1f938a0a1e362ceb59a2d597b669e9dcf5df267c595dbf38b45c81706a7324` |
| `HELD_OUT` Metrics JSON | `experiments/phoenix-contextual-retrieval-03/rev_c/results/it3_revc_heldout_eval.json` | `05e946d0f0e694a0fe87fa19adcb6acd3766ee60e04eee76309e678c4f4c07dc` |
| `HELD_OUT` Per-Query Predictions (`3,539` rows) | `experiments/phoenix-contextual-retrieval-03/rev_c/results/it3_revc_heldout_predictions.jsonl` | `36d087aa57cbc0d9944f9d854ffdc53d9b4b8234630c8dbed40be228916f09ef` |
| `HELD_OUT` Raw Execution Log | `experiments/phoenix-contextual-retrieval-03/rev_c/results/it3_revc_heldout_exec.log` | `2a697e8adab4638142163a57d2852064291d2d7cdea92b6783fef5c6921ee4cb` |
| Materialized `HELD_OUT` Cohort | `experiments/phoenix-contextual-retrieval-03/rev_c/cache/heldout_queries_and_qrels.json` | `5060e0c4953c7ec4ec8f5836c6aefb84040092b03e61e0e94c74a9791d4e6cfe` |
| Frozen `It3_RevC` Manifest *(Unchanged)* | `experiments/phoenix-contextual-retrieval-03/rev_c/IT3_REVC_CANDIDATE_MANIFEST.json` | `07eb9a2310bfe9ca4a36c81e3c09c28554516ca076790fd8f6183efa41520a1b` |
| Frozen `It3_T8` Manifest *(Unchanged)* | `experiments/phoenix-contextual-retrieval-03/IT3_CANDIDATE_MANIFEST.json` | `3dcb84fe31d5965e75f566dc71e69cdae2c4d83a8217a1916ea70798b7139829` |

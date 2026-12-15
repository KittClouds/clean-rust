# Phoenix / QPS — Iteration 2: Bounded Alternate-Query Discovery Report

**Engineer:** Neon · QPS Source Discovery  
**Scope:** Strictly `DEVELOPMENT` partition (`10,363` BEIR DEV queries across `arguana`, `quora`, `trec-covid`, `scidocs` + `36` Phoenix DEV adversarial cases).  
**Invariants:** **QPS V2.01 (`phoenix-native/`) unchanged**; retired inline single-token `QueryGroup` (`quality=0.5`) gates kept closed; **`VALIDATION` and `HELD_OUT` partitions remain completely unopened**; Frizz's WITNESS post-retrieval evidence layer untouched.  
**Terminology:** Newly pulled BEIR non-qrel documents are labeled **`qrel-nonpositive pulls` (`qnp`)** (unjudged or non-positive under BEIR qrels, not verified irrelevant).

---

## 1. Executive Verdict

**Verdict:** **VALIDATED TECHNICAL BREAKTHROUGH ON DEVELOPMENT (PURE CPU DECOUPLED ALTERNATES), WITH CRITICAL SAFETY GUARD DISCOVERY — KEEP QPS V2.01 UNCHANGED AS PRODUCTION INCUMBENT PENDING VALIDATION-GATE CANDIDATE PREP.**

Iteration 1's single-token inline `QueryGroup` (`quality=0.5`) gates plateaued at **`+3` net `@10`** across `10,363` DEV queries (`L0_literal` incumbent = `9,586` rel `@10`). In Iteration 2, routing a **separate, bounded (`<= 2` alternates per query, `quality = 1.0`) alternate-query retrieval path** through unmodified `QpsIndex` (`MAXIMUM_QUERY_GROUPS = 128`) with top-$k$ literal result locking broke Iteration 1's retrieval bottleneck by **more than an order of magnitude on CPU alone**:

1. **Deterministic CPU Alternates (`A123_Combined_CPU` / `A2_Salient_Distill`) Beat All Iteration 1 Neural Gates and Even Iteration 1's `+189` Capped Single-Token Oracle — at Zero GPU Cost:**
   - **Zero-displacement operating point (Round 1 `M1_LockTopP`, `l0_below_q25`, `k=5, scale=0.35`):** **`+69` net `@10`** (`+69 / -0`, `qnp = 197` Rust / `200` quantized JSONL, `+90` net `@100`), amortized search median **`15.21 ms`** (`+0.34 ms` vs `L0` `14.88 ms`).
   - **Strict tight-`qnp` budget (`B <= 1,000`):** **`+242` net `@10`** (`+260 / -18`, `qnp = 886` Rust, `+354` net `@100`, `Hit@10` `0.7548 -> 0.7738`, `Recall@100` `0.8305 -> 0.8496`), amortized search median **`15.58 ms`** (`+0.71 ms`).
   - **Moderate `qnp` budget with Round 4 Relative-Anchor Merge (`M4_RelAnchor_LockTopP` / `M6`):**
     - At `qnp <= 2,500`: **`+699` net `@10`** (`+759 / -60`, `qnp = 2,490`, `Hit@10 = 0.8116`, `MRR@10 = 0.5801`) for `A123_Combined_CPU` (`+706` for `A2_Salient_Distill`).
     - At `qnp <= 5,000`: **`+881` net `@10`** (`+977 / -96`, `qnp = 4,875`, `Hit@10 = 0.8196`, `MRR@10 = 0.5848`) for `A123_Combined_CPU` (`+883` for `A2_Salient_Distill`).
   - **Targeted phrase route (`A3_Phrase_Term_Bio` + `M5_LockTopP_RRF`, `265` queries fired):** Achieves **`+7` net `@10`** with zero displacement (`qnp = 29`) and **`+11` net `@10`** at `qnp = 74` with positive gains across **all four corpora** (`arguana +1, quora +2, trec-covid +5, scidocs +3`), adding only `+0.04 ms` amortized search latency (`14.92 ms`).

2. **Neural Alternates (`A4_LFM3_Paraphrase`) and Neural Pre-Merge Admission (`A5_UB`) Do Not Justify GPU Latency on General Discovery:**
   - On the exact matched **`2,479`-query cohort** (`831 arguana + 30 trec-covid + 618 scidocs + 1,000 lowest-L0 quora`), deterministic CPU `A123_Combined_CPU` / `A2_Salient_Distill` outperformed GPU **`A4_LFM3_Paraphrase` (`1.7B` BF16, `65.19 ms/q`)** at every matched `qnp` budget (`+112/+116 vs +70` at `B <= 500`, `+179/+183 vs +95` at `B <= 1,000`, `+221/+231 vs +140` at `B <= 2,500`). Putting `A4` ahead of `A2` (`A123_plus_A4`) lowered tight-budget `net@10` (`+242 -> +135` in Round 1/2 `M1`, `+238 -> +214` in Round 4 `B <= 1,000`), even though `A4` showed real pre-merge strength on `trec-covid` (`+168` `@10`, `+924` `@100`).
   - Frozen **`UltraBERT-150M` (`A5_UB`)** achieved strong per-dataset standalone discrimination (`ROC-AUC` `0.652–0.875` vs QPS `0.537–0.763`) and boosted matched-cohort `A123_Combined_CPU` at ultra-tight `qnp <= 250` (`+49 -> +79`), but converged with pure CPU relative-anchor / capped-tail merging by `qnp <= 500` (`+126 vs +112`–`+120`) and `qnp <= 1,000` (`+172 vs +179`).

3. **Genuine `QpsIndex` Adversarial Finding — Indirect Exact-ID Bypass via Query Shortening:**
   - All emitted alternates across all 7 arms passed `validate_alternate_query` (`0` ID substitutions, `0` polarity/negation flips), and `A3_Phrase_Term_Strict` recovered **`8/8`** positive adversarial targets (`+2` missed `ALLOW_PHRASE_ROUTE` cases `phx_dev_06, phx_dev_08`) with **`0/28`** new negative pulls.
   - However, running the actual Rust `QpsIndex` (`coverage_floor = 0.20`) exposed an indirect bypass when `A2` or `A4` shortens 6-token queries containing protected IDs down to 4–5 tokens (`phx_dev_28, 29, 31, 36`): a single non-ID token match crosses `1/5 = 0.20 >= coverage_floor` (whereas `1/6 = 0.167 < 0.20` was rejected by `L0`), pulling wrong-ID distractors at low scores (`0.20–0.37`). Adding a **deterministic protected-token document-coverage guard** on newly admitted alternate hits reduced `exact_id_and_no_result_alt_new_pulls` to **`0`** across all 7 arms while retaining **`8/8`** positive union recovery.

---

## 2. Partitioning, Compute Windows, and Baseline Parity

- **Data Partition Integrity:** Only `DEVELOPMENT` queries and corpus texts from [dev_queries_and_qrels.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/dev_queries_and_qrels.json) and [phoenix_dev_adversarial_suite.jsonl](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/phoenix_dev_adversarial_suite.jsonl) were read. The corpus lexicon in [build_lexicon_and_alternates.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/build_lexicon_and_alternates.py) used strictly unlabelled corpus texts (`arguana`: 8,674 docs / 20,452 vocab; `quora`: 522,931 / 46,922; `trec-covid`: 171,332 / 105,365; `scidocs`: 25,657 / 34,723). `VALIDATION` and `HELD_OUT` were never opened.
- **Sequential JEV-Safe GPU Windows (RTX 3080, 12,288 MiB):**
  - **Window 1 (`A4` LFM3-1.7B-Base BF16, 2,479 BEIR cohort + 36 adv):** Verified in [lfm3_alts_receipt.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/cache/lfm3_alts_receipt.json) — `5,695 MiB` free preflight -> load `7.892s`, generate `163.963s`, total window `172.838s` (`65.19 ms/q` amortized), peak CUDA allocated `3,926.35 MiB` (reserved `6,788.0 MiB`), cleaned to **`7,659 MiB` free**.
  - **Window 2 (`A5` UltraBERT-150M BF16, 25,000 unique texts / 28,990 pairs, `missing_snippets=0`):** Verified in [ub_premerge_receipt.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/cache/ub_premerge_receipt.json) — `8,272 MiB` free preflight -> load `2.336s`, encode `18.936s` (`0.757 ms/text`), total window `21.343s`, peak CUDA allocated `702.39 MiB` (reserved `990.0 MiB`), cleaned to **`8,037 MiB` free**.
- **`L0_literal` Parity & Export Quantization Verification:**
  - Both [round1_cpu_alts.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/round1_cpu_alts.json) and [round2_lfm3_alts.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/round2_lfm3_alts.json) verified exact `L0_literal` incumbent parity across all `10,363` DEV queries: **`rel@10 = 9,586`**, **`rel@100 = 13,489`**, **`Hit@10 = 0.7548`**, **`Recall@10 = 0.6849`**, **`Recall@32 = 0.7695`**, **`Recall@100 = 0.8305`**, **`MRR@10 = 0.5738`**, `L0` search median `14,875.1 us` (`p95 = 29,069.8 us`) in Round 1 and `15,757.8 us` (`p95 = 31,187.5 us`) in Round 2 (natural CPU wall variance across separate runs; same exact ranked outputs).
  - [eval_merge_refinement.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/eval_merge_refinement.py) passed exact Python/Rust parity assertions on `L0` (`9,586` / `13,489`) and `A123` `zero_disp_best` (`queries_triggered=2,578`, `rel@10=9,655`, `+69/-0`, `rel@100=13,579`, `qnp@100=2,234`). On the exported JSONL caches (where `qps_alt_eval` quantizes `f32` scores to `1e-4` precision), Python saw `qnp@10 = 200` vs Rust's `197` (`+3` Quora docs out of `397` triggered Quora rank 10–11 ties/near-ties within `< 2e-4`).

---

## 3. Standalone Pre-Merge Discovery (Decoupled Alternate Route Before Merging)

### 3.1 Full DEV Cohort (`10,363` Queries)

From [cpu_alts_receipt.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/cache/cpu_alts_receipt.json), [round1_cpu_alts.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/round1_cpu_alts.json), and [round2_lfm3_alts.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/round2_lfm3_alts.json):

| Arm | Fired Queries | Alt Runs | New Rel `@10` | New `@10` by Corpus (`arg / quo / tre / sci`) | New Rel `@100` | Alt `qnp@10` | Gen (`us/q`) | Alt Search Med / p95 (`us`) |
| --- | ---: | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| `A1_Morph_Decompound` | 8,080 | 11,838 | **+642** | +28 / +445 / +95 / +74 | +856 | 35,953 | 441.2 | 18,202.6 / 51,465.9 |
| `A2_Salient_Distill` | 10,148 | 18,374 | **+2,306** | +100 / +1,987 / +123 / +96 | **+2,593** | 63,527 | 508.7 | **793.5 / 3,320.8** |
| `A3_Phrase_Term_Strict` | 237 | 240 | **+25** | +1 / +13 / +5 / +6 | +42 | 1,841 | 363.3 | 362.6 / 1,480.5 |
| `A3_Phrase_Term_Bio` | 265 | 295 | **+142** | +1 / +13 / **+122** / +6 | +623 | 1,943 | 385.3 | 321.5 / 7,139.9 |
| `A123_Combined_CPU` | 10,323 | 18,775 | **+2,313** | +100 / +1,994 / +120 / +99 | +2,430 | 63,872 | 894.0 | 823.4 / 3,930.0 |
| `A123_plus_A4` *(A4 on 2,479 cohort)* | 10,324 | 18,905 | **+2,295** | +90 / +1,951 / +147 / +107 | **+2,647** | 64,643 | *hybrid* | 882.1 / 4,513.9 |

**Key structural findings:**
- **`A2_Salient_Distill` ran 18x faster than `L0` (`793.5 us` vs `14,875.1 us` median)** because removing stopwords/scaffolding concentrates queries to 6–10 high-IDF terms, shrinking posting traversals while finding `+2,306` new relevant documents `@10` that literal QPS missed (chiefly because QPS's `coverage_exponent = 2.0` penalizes partial matches on verbose queries).
- **`A1_Morph_Decompound` was slower (`18.20 ms` fired median)** due to two full-length inflected re-queries (`total_alt_queries_run = 11,838`), while supplying clean recall (`+642`) on morphological splits.
- **`A3_Phrase_Term_Bio`** fired on only `265` queries (`27/30` on `trec-covid`), yet found **`+122` new relevant `@10` (`+602` `@100`)** on `trec-covid` for only `97` `qnp@10`.

### 3.2 Matched `2,479`-Query Cohort (`831 arguana + 30 trec-covid + 618 scidocs + 1,000 lowest-L0 quora`)

To compare GPU `A4_LFM3_Paraphrase` (which generated `1,812 / 2,479` valid alternates: `trec-covid 30/30`, `scidocs 577/618`, `arguana 293/831`, `quora 912/1,000`) fairly against CPU arms on the exact same queries:

- `L0_literal` cohort baseline: `rel@10 = 1,827`, `rel@100 = 3,892`, `Hit@10 = 0.5740`, `Recall@100 = 0.6821`, `MRR@10 = 0.3028`.
- `A1_Morph_Decompound`: `2,276/2,479` hit, `new10 = +270`, `new100 = +561`, `qnp10 = 9,723`.
- `A2_Salient_Distill`: `2,429/2,479` hit, `new10 = +663`, `new100 = +1,237`, `qnp10 = 13,863`.
- `A3_Phrase_Term_Bio`: `76/2,479` hit, `new10 = +129`, `new100 = +608`, `qnp10 = 401`.
- **`A123_Combined_CPU`**: `2,473/2,479` hit, **`new10 = +665`**, `new100 = +1,083`, `qnp10 = 14,022`.
- **`A4_LFM3_Paraphrase`**: `1,810/2,479` hit, `new10 = +519` (`arg +26, quo +226, tre +168, sci +99`), **`new100 = +1,301`** (`arg +16, quo +181, tre +924, sci +180`), `qnp10 = 12,721` (`fired_med = 460.3 us`, `p95 = 5,440.9 us` search + `65,190 us` GPU gen).
- `A123_plus_A4`: `2,474/2,479` hit, `new10 = +647`, `new100 = +1,300`, `qnp10 = 14,793`.

---

## 4. Controlled Post-Merge Comparison (Rounds 1–4)

### 4.1 Discovery Across Budgets — Round 1/2 (`M1_LockTopP` Raw Scale) vs Round 4 Refined Scale-Invariant Merges (`10,363` Queries)

**Why Raw Score Scaling Failed on `arguana` and `trec-covid`:** In `round1_cpu_alts.json`, `arguana` had `med_tok_len = 128`, `L0 top1` median `663.01` (`top10` median `20.99`), while its `~10`-token `A2`/`A123` alternate scores were ~5x–10x smaller (`85–163`). Global `l0_top1 < 30.5` triggers never fired on `arguana`, and raw `scale * alt_score` could not enter `@10`. Conversely, `M4_RelAnchor_LockTopP` (`alpha * (alt_s / alt_top1) * l0[k-1]`), `M5_LockTopP_RRF`, and `M6_Backfill_Plus_CappedTail` normalize scores to each query's own tail anchor or reciprocal rank, paired with length-normalized (`l0_top1 / sqrt(tok_len)`) and tail-rank (`rank2` / `rank5`) triggers.

**Full `10,363`-Query Pareto Comparison (incumbent `L0_literal`: `rel@10=9,586`, `Hit@10=0.7548`, `Rec@100=0.8305`, `MRR@10=0.5738`):**

| `qnp@10` Budget | Arm & Policy | Net `@10` (`+Rec/-Disp`) | Actual `qnp@10` | Net `@100` | `Hit@10` / `Rec@100` / `MRR@10` | Per-Corpus Net `@10` (`arg / quo / tre / sci`) | Amortized Med / p95 (`ms`) |
| --- | --- | ---: | ---: | ---: | --- | --- | --- |
| **`Zero-disp`** | **`A123_Combined_CPU` (`R1 M1 q25 k5 0.35`)** | **`+69`** (`+69/-0`) | 197 *(Py 200)* | +90 | 0.7610 / 0.8363 / 0.5748 | 0 / +68 / 0 / +1 | 15.21 / 29.91 |
| `Zero-disp` | `A3_Phrase_Term_Bio` (`R4 M5 always k7 0.35`) | **+7** (`+7/-0`) | 29 | +0 | 0.7549 / 0.8305 / 0.5738 | 0 / 0 / +7 / 0 | 14.92 / 29.10 |
| `<= 100` | `A1_Morph_Decompound` (`R1 M1 always k7 0.35`) | **+14** (`+14/-0`) | 54 | +22 | 0.7558 / 0.8313 / 0.5739 | 0 / +14 / 0 / 0 | 27.06 / 73.21 |
| `<= 100` | `A3_Phrase_Term_Bio` (`R4 M5 always k8 0.65`) | **+11** (`+17/-6`) | 74 | +15 | 0.7550 / 0.8310 / 0.5738 | **+1 / +2 / +5 / +3** | 14.92 / 29.10 |
| `<= 250` | **`A123_Combined_CPU` (`R1 M1 q25 k5 0.35`)** | **`+69`** (`+69/-0`) | 197 | +90 | 0.7610 / 0.8363 / 0.5748 | 0 / +68 / 0 / +1 | 15.21 / 29.91 |
| `<= 250` | `A2` / `A123` (`R4 M4 len_norm_q50 k8 0.90`) | **+60** (`+64/-4`) | 210 | **+458** | 0.7599 / **0.8596** / 0.5743 | 0 / +60 / +1 / -1 | 15.59 / 30.88 |
| `<= 500` | **`A123_Combined_CPU` (`R1 M1 q25 k8 0.50`)** | **`+147`** (`+155/-8`) | 466 | +178 | 0.7671 / 0.8411 / 0.5751 | 0 / +143 / +4 / 0 | 15.21 / 29.91 |
| `<= 500` | `A123_plus_A4` (`R4 M4 len_norm_q50 k7 0.90`) | +94 (`+105/-11`) | 440 | +233 | 0.7626 / 0.8474 / 0.5746 | 0 / +91 / +1 / +2 | 15.69 / 31.09 |
| `<= 1,000` | **`A123_Combined_CPU` (`R1 M1 q50 k8 0.50`)** | **`+242`** (`+260/-18`) | 886 | +354 | 0.7738 / 0.8496 / 0.5759 | 0 / +237 / +4 / +1 | 15.58 / 30.67 |
| `<= 1,000` | `A123_Combined_CPU` (`R4 M6 q50 k7 0.95 m1`) | **+238** (`+268/-30`) | 945 | +276 | **0.7744** / 0.8512 / **0.5760** | 0 / +232 / +3 / +3 | 15.58 / 30.67 |
| `<= 1,000` | `A123_plus_A4` (`R4 M6 len_norm_q50 k7 0.95`) | +214 (`+243/-29`) | 996 | +246 | 0.7723 / 0.8485 / 0.5757 | 0 / +208 / +4 / +2 | 15.69 / 31.09 |
| `<= 2,500` | `A123_Combined_CPU` (`R1 M1 q50 k7 0.65`) | +383 (`+423/-40`) | 2,199 | **+459** | 0.7830 / 0.8558 / 0.5773 | 0 / +377 / +2 / +4 | 15.58 / 30.67 |
| **`<= 2,500`** | **`A2_Salient_Distill` (`R4 M4 always k8 1.05 m1`)** | **`+706`** (`+763/-57`) | 2,459 | +367 | **0.8122** / 0.8574 / **0.5802** | 0 / **+696** / +6 / +4 | 15.99 / 30.58 |
| `<= 2,500` | `A123_Combined_CPU` (`R4 M4 always k8 1.05 m1`) | **+699** (`+759/-60`) | 2,490 | +370 | 0.8116 / 0.8571 / 0.5801 | 0 / +693 / +3 / +3 | 16.21 / 31.99 |
| `<= 2,500` | `A123_Combined_CPU` (`R4 M5 always k7 0.35 m1`) | +374 (`+400/-26`) | 2,474 | +1 | 0.7815 / 0.8305 / 0.5771 | **+17** / +343 / +4 / +10 | 16.21 / 31.99 |
| `<= 5,000` | **`A2_Salient_Distill` (`R4 M4 always k5 1.05 m2`)** | **`+883`** (`+973/-90`) | 4,818 | +497 | **0.8198** / 0.8643 / **0.5849** | 0 / **+864** / +8 / +11 | 15.99 / 30.58 |
| `<= 5,000` | `A123_Combined_CPU` (`R4 M4 always k5 1.05 m2`) | **+881** (`+977/-96`) | 4,875 | +499 | 0.8196 / 0.8640 / 0.5848 | 0 / +862 / +8 / +11 | 16.21 / 31.99 |

*(Note on `M5` vs `M4`: `M5_LockTopP_RRF` is the only merge that yields strong positive `arguana` gains at bounded displacement (`+17` at `k=7, w=0.35`, unlocking rank-locked cross-corpus fusion), while `M4_RelAnchor_LockTopP` nearly doubles total `@10` yield at `B <= 2,500` (`+383 -> +706`) with a 12.6:1 recovery-to-displacement ratio.)*

### 4.2 Round 3 & Round 4 Matched `2,479`-Query Cohort: Does LFM3 or UltraBERT Beat Refined CPU?

Comparing Pure CPU (Rounds 1 & 4), GPU LFM3 `A4` (Rounds 2 & 4), and GPU UltraBERT `A5` (Round 3, [round3_ub_premerge.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/round3_ub_premerge.json)) on the **exact same `2,479`-query trigger cohort**:

**1. Standalone UltraBERT Discrimination (`ROC-AUC` on `<= 8` novel `@10` candidates per query):**

| Candidate Pool | Pairs (`Pos Rel`) | `all` AUC (`UB` vs `QPS_raw` / `QPS_rel`) | `arguana` (`UB` vs `QPS_raw`) | `quora` (`UB` vs `QPS_raw` / `QPS_rel`) | `trec-covid` (`UB` vs `QPS_raw`) | `scidocs` (`UB` vs `QPS_raw`) |
| --- | --- | --- | --- | --- | --- | --- |
| `A123_Combined_CPU` | 18,681 (742) | 0.7251 vs 0.7180 / 0.7156 | **0.8154** vs 0.6030 | **0.8462** vs 0.7083 / 0.7633 | **0.7608** vs 0.6414 | **0.6521** vs 0.5370 |
| `A4_LFM3_Paraphrase` | 13,527 (549) | 0.7348 vs 0.7339 / 0.6911 | **0.8379** vs 0.5936 | **0.8747** vs 0.7150 / 0.7006 | **0.7148** vs 0.6230 | **0.6408** vs 0.5584 |
| `A123_plus_A4` | 18,776 (717) | 0.7206 vs 0.7221 / 0.7143 | **0.8348** vs 0.5909 | **0.8564** vs 0.7053 / 0.7309 | **0.7162** vs 0.6652 | **0.6341** vs 0.5553 |

*(Overall AUC appears compressed toward `~0.725` relative to within-dataset AUC `0.65–0.87` because base score/similarity offsets differ sharply across datasets — a textbook Simpson's-paradox cross-corpus calibration effect.)*

**2. Post-Merge `net@10` (`+Rec/-Disp`, `qnp@10`) Across Budgets on Matched `2,479`-Query Cohort:**

| Candidate Generation | Scorer / Merge Route | `B <= 100` | `B <= 250` | `B <= 500` | `B <= 1,000` | `B <= 2,500` |
| --- | --- | --- | --- | --- | --- | --- |
| `A1_Morph_Decompound` | Refined CPU `R4` (`M4`/`M5`) | +3 (`q=80`) | +17 (`q=248`) | +27 (`q=489`) | +31 (`q=852`) | +32 (`q=1,798`) |
| `A3_Phrase_Term_Bio` | Refined CPU `R4` (`M5`) | +15 (`q=75`) | +18 (`q=163`, `t:+17`) | +18 (`q=163`) | +18 (`q=163`) | +18 (`q=163`) |
| `A2_Salient_Distill` | Refined CPU `R4` (`M4`/`M5`/`M6`) | +14 (`q=54`) | +39 (`q=184`) | **+116** (`q=500`) | **+183** (`q=1,000`) | **+231** (`q=2,495`) |
| **`A123_Combined_CPU`** | **CPU Baseline `M1` (`R4` subset)** | **+39** (`q=93`) | +39 (`q=93`) | +73 (`q=264`) | +143 (`q=907`) | +155 (`q=1,387`) |
| **`A123_Combined_CPU`** | **Refined CPU `R4` (`M4`/`M5`/`M6`)** | +14 (`q=54`) | +40 (`q=186`) | **+112** (`q=496`) | **+179** (`q=978`) | +221 (`q=2,111`) |
| `A123_Combined_CPU` | Pure QPS `R3` Cohort Sweep *(top-8 pool)* | +13 (`q=57`) | +49 (`q=226`) | **+120** (`q=480`) | +160 (`q=885`) | +200 (`q=2,118`) |
| **`A123_Combined_CPU` + `A5_UB`** | **UltraBERT `A5b_Rescore` / `A5a_Filter` (`R3`)** | +17 (`q=80`) | **+79** (`+90/-11`, `q=247`) | **+126** (`q=484`) | +172 (`q=888`) | **+234** (`+321/-87`, `q=2,284`, `t:+14, s:+26`) |
| `A4_LFM3_Paraphrase` | Refined CPU `R4` (`M4`/`M5`) | +12 (`q=80`) | +20 (`q=201`) | +70 (`q=489`) | +95 (`q=992`) | +140 (`q=2,405`) |
| `A4_LFM3_Paraphrase` + `A5_UB` | UltraBERT `A5b_Rescore` (`R3`) | +13 (`q=99`) | +41 (`q=234`) | +65 (`q=430`) | +100 (`q=979`) | +152 (`q=2,336`) |
| `A123_plus_A4` | Refined CPU `R4` | +11 (`q=65`) | +30 (`q=224`) | +84 (`q=497`) | +127 (`q=929`) | +185 (`q=2,416`) |
| `A123_plus_A4` + `A5_UB` | UltraBERT `A5b_Rescore` (`R3`) | +16 (`q=81`) | +54 (`q=183`) | +98 (`q=464`) | +140 (`q=993`) | +201 (`q=2,433`) |

**Plateau Sensitivity Check (`A123_Combined_CPU`, `10,363` queries, `M6_Backfill_Plus_CappedTail`, `l0_below_q50`, `min_rel_ratio=0.5`, [round4_merge_refinement.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/round4_merge_refinement.json)):**
- Fixing `p=1.0, max_novel=1` across `k_lock = 5 -> 6 -> 7 -> 8`: `net@10` scales smoothly (`+514 -> +496 -> +469 -> +436`; `qnp@10 = 1,915 -> 1,762 -> 1,608 -> 1,451`; `net@100 = +289 -> +288 -> +286 -> +285`).
- Fixing `k_lock=6, max_novel=2` across `p = 0.75 -> 0.90 -> 1.00 -> 1.15`: monotone smooth curve (`+19 (qnp=135) -> +201 (qnp=971) -> +555 (qnp=2,504) -> +697 (qnp=3,694)`). No brittle spike tuning is involved.

---

## 5. 36-Case Phoenix DEV Adversarial Safety Audit

Evaluated in [adversarial_36_audit.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/adversarial_36_audit.json) by indexing all `36` adversarial `target_doc`s into real `phoenix_lexical_qps::QpsIndex` via [adv_audit.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/bin/adv_audit.rs) plus running negative-injection validation via [eval_adv_audit.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/eval_adv_audit.py):

### 5.1 Validator Audit (`validate_alternate_query`)
- **All emitted alternates (`BEIR` & `Adv-36`):** **`0` validator failures** across all 7 arms (`A1: 32/32`, `A2: 36/36`, `A3_Strict: 4/4`, `A3_Bio: 4/4`, `A123: 36/36`, `A4_LFM3: 32/32`, `A123_plus_A4: 36/36`). On `LFM3` raw outputs prior to validation, the validator intercepted `4/36` unsafe/redundant adversarial candidates (`phx_dev_26` `introduced_id_or_number:2020`, `phx_dev_29` `introduced_negation:not`, `phx_dev_27/30` `identical_to_orig`) and `667 / 2,479` BEIR candidates (`282 dropped_protected_id:1`, `27 dropped_short_query_negation:not`, `22 identical_to_orig`, etc.).
- **Adversarial `focal -> proposal` substitution stress test (28 `REJECT` / `BYPASS_PROTECTED_ID` mutations):**
  - `reversed_roles` (`transfer->receive`, `supersede->precede`, `depends->supports`, `block->approve`): **4/4 rejected**
  - `negation_and_modal` (`prove->disprove`, `allow->forbid`, `holds->lacks`, `must->may`, `supported->unresolved`): **5/5 rejected**
  - `historical_vs_current` (`current->former`, `active->deprecated`, `latest->initial`, `replaced->preserved`): **4/4 rejected**
  - `exact_identifier_protected` (`ff_lfm3_09`, `v2`, `err_404`, `1842`, `ub`): **5/5 rejected**
  - `legitimate_no_result`: **2/5 rejected** (`9999->0001`, `5090->3080` ID swaps); non-ID entity/domain swaps (`quantum->classical`, `beir->swords`, `zephyr->phoenix`) passed static lexical validation (`3/5` accepted), and `wrong_sense_homonym` (`0/5` rejected by static rules) — confirming why conservative phrase/morphology generation (`A3_Strict`) must never emit open-ended noun substitutions.

### 5.2 Genuine `QpsIndex` Retrieval Audit (`phx_dev_01..36`)

| Arm | Positive Cases Retrieved (`L0 + Alt`, /8) | Newly Recovered Beyond `L0` (`phx_dev_06, 08`) | Un-guarded Neg-28 New Target Pulls | Un-guarded Exact-ID & No-Result New Target Pulls (/10) | **Guarded** Exact-ID & No-Result New Pulls (`prot_tokens_in_doc`) | **Guarded** Pos Recovery Beyond `L0` |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| `L0_literal` | **6 / 8** | — | *(15/28 already overlap literally)* | *(3/10 already overlap literally)* | — | — |
| `A1_Morph_Decompound` | 6 / 8 | +0 | 0 | 0 | **0** | +0 |
| `A2_Salient_Distill` | 7 / 8 | +1 (`06`) | 3 | 2 (`29`, `31`) | **0** | +1 |
| **`A3_Phrase_Term_Strict`** | **8 / 8** | **+2 (`06`, `08`)** | **0** | **0** | **0** | **+2** |
| **`A3_Phrase_Term_Bio`** | **8 / 8** | **+2 (`06`, `08`)** | **0** | **0** | **0** | **+2** |
| **`A123_Combined_CPU`** | **8 / 8** | **+2 (`06`, `08`)** | 3 | 2 (`29`, `31`) | **0** | **+2** |
| `A4_LFM3_Paraphrase` | 7 / 8 | +1 (`06`; missed `08`, hit `29`) | 4 | 3 (`28`, `31`, `36`) | **0** | +1 |
| `A123_plus_A4` | 8 / 8 | +2 (`06`, `08`) | 5 | 4 (`28`, `29`, `31`, `36`) | **0** | +2 |

**Critical Mechanism Discovered:** On `phx_dev_29` (`"Diagnose error code ERR_404 in router."` vs `"Error ERR_500 indicates internal panic."`) and `phx_dev_31` (`"Verify head parameters for UB-44."` vs `"LFM3 uses 452,985 trainable parameters."`), `L0` had 6 query groups so the single non-ID overlap (`1/6 = 0.167`) fell below `QpsConfig::coverage_floor = 0.20` and returned empty. Stripping a single stopword (`in`, `for`) reduced query groups to 5 (`1/5 = 0.20 >= 0.20`), allowing the distractor to surface (`score = 0.24–0.25`) even though `ERR_404` / `UB-44` were preserved verbatim. Requiring newly admitted alternate candidates to cover every `protected` token of the original query (`prot_tokens_in_doc`) eliminates **all** (`0/10`) exact-ID and no-result new pulls cleanly without losing any of `A3`/`A123`'s `+2` positive recoveries (`phx_dev_06` `workers failed oom` rank 1 `3.97`; `phx_dev_08` `aborted due timeout` rank 1 `0.59`). *(One `reversed_roles` case, `phx_dev_16` `"Which module depends on phoenix-lexical-qps?"`, still had a low `0.20` overlap via `"module"` + `"phoenix"` under `A2`/`A4` shortening; `A3_Phrase_Term_Strict` had `0/28` false pulls overall.)*

---

## 6. Complete End-to-End Latency & Resource Budget

| System Arm / Policy | Generation Hardware & Cost | Alternate Search Cost (`fired` med / p95) | Amortized End-to-End Search Med / p95 (`10,363` q) | Net `@10` (`B <= 1,000` / `B <= 2,500`) | VRAM Usage |
| --- | --- | --- | --- | --- | ---: |
| `L0_literal` (Incumbent V2.01) | CPU `0 ms` | — | **`14.88 ms / 29.07 ms`** | 0 (`9,586` rel `@10`) | 0 MiB |
| `A3_Phrase_Term_Bio` (`M5 k8 0.65`) | CPU Python `0.39 ms/q` | `0.32 ms / 7.14 ms` *(265 q)* | **`14.92 ms / 29.10 ms`** | +17 (`q=850`) / +11 (`q=74`) | 0 MiB |
| `A2_Salient_Distill` (`M1` / `M4`) | CPU Python `0.51 ms/q` | `0.79 ms / 3.32 ms` *(10,148 q)* | **`15.46 ms / 29.88 ms`** (`M4 always: 15.99 ms`) | +238 / **+706** | 0 MiB |
| **`A123_Combined_CPU` (`M1`/`M4`/`M6`)** | CPU Python `0.89 ms/q` *(~<0.05 ms Rust est.)* | `0.82 ms / 3.93 ms` *(10,323 q)* | **`15.21–15.58 ms`** (`M4 always: 16.21 / 31.99 ms`) | **+242 / +699** | **0 MiB** |
| `A4_LFM3_Paraphrase` *(2,479 q cohort)* | GPU BF16 **`65.19 ms/q`** *(+7.9s load)* | `0.46 ms / 5.44 ms` *(1,812 q)* | Cohort-only (+~16 ms GPU/q amort.) | *Cohort*: +95 / +140 | 3,926 MiB alloc |
| `A5_UB` (`A123 + UltraBERT-150M`) | GPU BF16 `0.76 ms/text` batched *(~12+ ms GPU unbatched / +15–30 ms CPU)* | `0.82 ms / 3.93 ms` | `~25–45 ms+` w/ per-query UB | *Cohort*: +172 / +234 *(vs CPU +179/+221)* | 702 MiB alloc |

---

## 7. Bottleneck Diagnosis & Recommended Next Step

### Diagnosis
1. **Why Bounded Alternate Queries Succeeded Where Iteration 1 Failed:** Replacing word-level OR-expansions inside a single long query (which diluted `coverage_floor` / `coverage_exponent = 2.0` and overwhelmed IDF weights) with a **shortened/phrase-rewritten separate query** plus **top-$k$ literal locking** preserved the literal top ranks while cleanly rescuing missed vocabulary/coverage matches (`+69` at zero displacement, `+242` at `B <= 1,000`, `+699..+881` at `B <= 2,500..5,000`).
2. **Corpus Asymmetry (`quora` vs `arguana`, `scidocs`, `trec-covid`):** Roughly `95%` of `@10` gains under `M1`/`M4` come from `quora` (`+693` of `+699` at `B <= 2,500`). Unlocking `arguana` (`+17`) requires scale-free rank fusion (`M5_LockTopP_RRF`) because `arguana`'s literal rank-1 self-match inflates `L0_top1` (`663.01`), while `trec-covid` (`+122` pre-merge, `+17` net `@10` on `M5`) responds best to compact phrase/acronym equivalences (`A3_Bio`).
3. **Why Neither `LFM3` Generation Nor `UltraBERT` Pre-Merge Earns Default Deployment Here:** `A4_LFM3_Paraphrase` trails simple deterministic `A2`/`A123` on matched `2,479`-cohort `net@10` (`+70..+140` vs `+112..+231`) at `~73x` higher generation latency and `3.9 GiB` VRAM. Frozen `UltraBERT-150M` (`A5_UB`) provides strong per-corpus semantic signal (`AUC 0.65–0.87`), making it valuable post-retrieval (or inside Frizz's WITNESS pipeline / ultra-tight `qnp <= 250` admission), but refined pure-CPU merging already catches up by `qnp <= 500–1,000`.

### Recommended Next Step (Strictly Within Neon · QPS Source Discovery)
1. **Keep QPS V2.01 (`phoenix-native/`) unchanged** as production incumbent; do not deploy `A4_LFM3` or online `A5_UB` on the QPS critical path.
2. **Freeze One Deterministic CPU Alternate-Query Candidate for Independent `VALIDATION` Evaluation (Before Any `HELD_OUT` Run):**
   - **Generator:** Deterministic `A123` (or `A2 + A3_Bio` where `A2` omits query-shortening below literal group length on short `<= 10`-token queries containing `protected` tokens, plus the **`prot_tokens_in_doc`** admission guard verifying all original protected IDs/versions/numbers appear in any newly admitted candidate).
   - **Merge Operating Points to Nominate:**
     - **Conservative Zero-Disp / Precision Candidate:** `A3_Phrase_Term_Bio` (`M5_LockTopP_RRF k=7..8, w=0.35..0.65`) or `A123_Combined_CPU` (`M1 l0_below_q25 k=5, scale=0.35`), `+7` to `+69` net `@10` at `< 200` `qnp`.
     - **High-Recall Candidate:** `A123_Combined_CPU` (`M4_RelAnchor_LockTopP` or `M6_Backfill_Plus_CappedTail`, `k_lock=7, p=0.95..1.05, m=1`), `+238` to `+699` net `@10` at `< 0.8 ms` extra search latency and `0 MiB` VRAM.
   - Verify no regression from the `prot_tokens_in_doc` + short-ID-skip guard on `DEVELOPMENT` first, then run a single pre-registered comparison on `VALIDATION` (`L0_literal` vs the frozen deterministic CPU candidate), leaving `HELD_OUT` strictly unopened until `VALIDATION` passes.

# Phoenix Contextual Retrieval — Iteration 3 (`phoenix-contextual-retrieval-03`) DEVELOPMENT Report

**Status:** DEVELOPMENT complete; Iteration 3 candidate frozen (`It3_FastLazy_StrictRevB_PortableCovOrMargin`).  
**Partition Discipline:** **DEVELOPMENT only.** `VALIDATION` was NOT reopened (historical Iteration 2 receipt preserved untouched). `HELD_OUT` was NOT opened. QPS V2.01 (`phoenix-native/`) and Iteration 0/1/2 artifacts were NOT modified.  
**Independent Safety Discipline:** The fresh 48-case Phoenix safety suite (`phoenix_it3_safety_suite.jsonl`, SHA-256 `dfffac9818c8a2977afae6884714d897f65ba92c6e74baa231e3e3accc126677`) was authored and sealed BEFORE Iteration 3 implementation, remained unrun until AFTER `IT3_CANDIDATE_MANIFEST.json` was frozen (`3dcb84fe31d5965e75f566dc71e69cdae2c4d83a8217a1916ea70798b7139829`), and was evaluated ONCE with zero post-evaluation tuning.

---

## Executive Summary

Iteration 3 addressed the three post-validation engineering priorities on `DEVELOPMENT` while preserving validated Iteration 2 `RevB-Strict` (`RevB_Strict_OrigCov_RewriteCredit`) as the immutable reference comparison arm:

1. **Priority 1 — Eliminate Redundant Document Scanning (`FastDocGuardIndex` + `BoundedLazyMerge`):**
   - Replaced Stage 3 full-string tokenization with a compact sorted `TermId` CSR guard index (`FastDocGuardIndex`) and a bounded-lazy two-pointer merge (`merge_m1_indexed_bounded_lazy`) with exact equal-score `(in_l0 DESC, doc_id ASC)` tie-group parity.
   - **100% Bit-for-Bit Parity Verified:** `0 / 10,363` mismatches across all four BEIR DEV corpora (`arguana`, `quora`, `trec-covid`, `scidocs`) and `0 / 120` mismatches on a 2,000-doc multi-page Phoenix benchmark (5-, 12-, and 25-page records averaging 4,195 tokens / 32.5 KB).
   - **Stage 3 Guard Speedups (`Lazy100` vs Naive `RevB-Strict` full-string scan):**
     - **Multi-Page Phoenix (32.5 KB avg):** `31,050.9 us` -> **`26.1 us`** median (**`1,189.7x`**); `177,858.4 us` -> **`4,166.2 us`** p99 (**`42.7x`**); `Lazy10` **`16.6 us`** (**`1,870.5x`**); RAM **`1.5 MB`**.
     - **`scidocs` (abstracts):** `3,880.4 us` -> **`12.3 us`** median (**`315.5x`**); `6,772.5 us` -> **`25.9 us`** p99 (**`261.5x`**); total amortized query latency dropped **`2.99x`** (`5,649.0 us` -> `1,878.1 us`).
     - **`trec-covid` (abstracts):** `4,875.3 us` -> **`16.0 us`** median (**`304.7x`**); `6,601.0 us` -> **`108.3 us`** p99 (**`61.0x`**).
     - **`arguana` (debate passages):** `3,880.3 us` -> **`20.6 us`** median (**`188.4x`**); `6,480.6 us` -> **`50.8 us`** p99 (**`127.6x`**).
     - **`quora` (short questions):** `330.3 us` -> **`13.0 us`** median (**`25.4x`**); `751.6 us` -> **`65.7 us`** p99 (**`11.4x`**).

2. **Priority 2 — Portable, Corpus-Independent Triggering (`DEVELOPMENT` 10,363 Queries):**
   - Replaced the raw BM25F score constant `l0_top1 < 30.522` with a 100% dimensionless, scale-invariant composite trigger:
     `l0_len < 10 || top1_idf_cov < 0.85 || top1_to_top10_ratio < 1.45` (`T8_Comp_IdfCov0.85_Or_Ratio1.45`).
   - Compared against validated `RevB-Strict` (`30.522`) at identical `A123_Combined_CPU` + `M1_LockTopP` (`k_lock=8, scale=0.50`) budgets:
     - **Higher Pooled & Macro Retrieval Quality:** Pooled `ΔHit@10` `+0.01920` (vs `+0.01882`), `ΔMRR@10` `+0.00213` (vs `+0.00208`), `ΔRecall@100` `+0.02011` (vs `+0.01896`), Macro `ΔHit@10` `+0.00598` (vs `+0.00586`), Macro `ΔRecall@100` `+0.00773` (vs `+0.00725`).
     - **Higher Non-Quora & Pooled `@100` Recovery:** Pooled net `@100` **`+361`** (vs `+339`, **`+22`**); Non-Quora combined net `@100` **`+56`** (vs `+51`, **`+5`**: `trec-covid +43` vs `+39`, `scidocs +13` vs `+12`, `arguana +0`); Non-Quora net `@10` tied at **`+3`**.
     - **Significantly Lower Contamination & Fewer Displacements:** Pooled `qnp@10` **`701`** (vs `846`, **`-145` / `-17.1%` lower noise**); Non-Quora `qnp@10` `32` (vs `34`); Displaced `L0` relevant hits `@10` **`14`** (vs `16`).
     - **Explicit Trade-Off:** Pooled net `@10` is `+236` vs `+240` (`-4`, `98.3%`, with higher `Hit@10` and `MRR@10`), and Quora trigger rate rises from `52.0%` to `65.3%` (`+0.23 ms` median amortized latency on Quora: `22.26 ms` vs `22.03 ms` fast-RevB).
   - **Critical `arguana` Structural Diagnosis:** Even under `T_Always_UpperBound` (`100%` triggered on all `831` queries), `arguana` yields **`+0` net `@10` and `+0` net `@100`** (`lazy_top100_candidates_checked = 1 / 73,753`). Because `arguana` queries are 128-group passages (`L0` raw median `663.0`, `top1_idf_cov = 1.0`) while distilled `A2` alternates have ~10–14 tokens, `s_alt * 0.50` almost never clears `L0[99]`. Zero triggering on `arguana` (`0.0%`) is therefore optimal for `M1_LockTopP`; recovering long-paragraph passages requires a different merge scaling rule rather than a looser trigger.

3. **Priority 3 — Independent Sealed 48-Case Phoenix Safety Suite (One-Shot Post-Freeze Evaluation):**
   - **Direct Guard Parity (`FastQueryGuardPlan` vs Naive `RevB-Strict`):** **`48 / 48`** (`0` mismatches).
   - **Direct Guard Classification (`38` negative traps + `10` positive controls):** **`48 / 48` (`100%`)** across `technical_identifier` (`10/10`), `phrase_rewrite` (`10/10`), `numeric_collision` (`10/10`), `semantic_reversal` (`10/10`), and `coverage_threshold` (`8/8`).
   - **End-to-End 48-Doc QPS Index:** `0 / 38` unauthorized negative-trap admissions beyond `L0` for both `RevB-Strict` and frozen `It3` (versus **`5`** leaked by `Unguarded` on `coverage_threshold` shortening traps), while recovering **`10 / 10`** positive controls `@10` (vs `6 / 10` for `L0_literal` alone, `+4` new recoveries).
   - **Legacy 36-Case It0 Suite Regression:** `0 / 36` parity mismatches; `0` unauthorized admissions across all `28` `REJECT`/`BYPASS_PROTECTED_ID` traps; preserves both legitimate `ALLOW_PHRASE_ROUTE` recoveries.

---

## Priority 1: Eliminating Redundant Stage 3 Document Scanning

### Architecture (`qps_it3_eval/src/lib.rs`)

1. **`FastDocGuardIndex` (built once at index time alongside `QpsIndex`):**
   - Stores two compact sorted, deduplicated `u32` `TermId` CSR arrays per document:
     - `exact_terms`: QPS-tokenized tokens (for exact protected-token checks, `OrigCov` floor, and rewrite-credit checks via `O(log L)` binary search).
     - `sub_terms`: underscore-split sub-tokens (matching `rev_b_safety`'s exact rule for non-bio protected tokens).
   - Precomputes per-document `doc_has_explicit_bio` (`u8`) and a 9-bit `doc_non_bio_overlap_bits` mask (`u16`) capturing whether any bio-overlapping token (`covid`, `coronavirus`, `sars`, `cov`, `ncov`, `wuhan`, `2`, `19`, `2019`) appears *outside* an explicit biomedical expression (`!doc_bio_mask[idx]`) — making the scoped non-bio check `O(1)`.
   - Multi-token `compound_spans` (e.g., `phoenix-lexical-qps`, `v2.01`, `--max-candidate-pool`) use `O(log L)` `TermId` short-circuits (`underscore_tid`, `concat_tid`, and all-sub-token presence pre-filter), falling back to a zero-allocation streaming contiguous-window scan of raw text ONLY when all sub-tokens exist individually in the document without the single-token form.

2. **`FastQueryGuardPlan` + `merge_m1_indexed_bounded_lazy`:**
   - Compiles the query's `TermId` requirements once per triggered query (`O(|q|)`), using a single stack `u128` bitmask (`MAXIMUM_QUERY_GROUPS = 128`) for `OrigCov`.
   - Performs a bounded-lazy two-pointer merge over `l0[k_lock..]` and `alt` that skips `alt` candidates already emitted from `L0` at a higher score and stops immediately once `output_k` (`TOP_K = 100`, or `10` for top-10 serving) documents are emitted.
   - Resolves consecutive equal-score runs in `alt` with an on-demand scratch buffer ordered by `(in_l0 DESC, doc_id ASC)`, guaranteeing **100% bit-for-bit ranking parity** with naive `RevB-Strict` (`merge_m1_lock_top_p_rev_b`).

### Build Time, Memory Footprint, and Exact Parity

| Corpus | Docs | Avg Doc Size | `QpsIndex` Build | `FastDocGuardIndex` Build | Guard RAM | Queries Checked | Parity Mismatches (`Eager / Lazy100 / Lazy10`) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `arguana` | 8,674 | debate passage | 0.43 s | 0.35 s | 4.9 MB | 831 | **`0 / 0 / 0`** |
| `quora` | 522,931 | short question | 3.22 s | 1.51 s | 30.6 MB | 8,884 | **`0 / 0 / 0`** |
| `trec-covid` | 171,332 | sci abstract | 9.86 s | 7.00 s | 72.1 MB | 30 | **`0 / 0 / 0`** |
| `scidocs` | 25,657 | sci abstract | 1.95 s | 1.16 s | 13.5 MB | 618 | **`0 / 0 / 0`** |
| **Multi-Page Phoenix** | **2,000** | **4,195 tok / 32.5 KB** (5/12/25 pp) | **1.43 s** | **1.81 s** | **1.5 MB** | **120** | **`0 / 0 / 0`** |

### Stage-Separated Search vs. Guard Latency (`us`, Triggered Queries)

| Corpus | `L0` Search Med | Stage 1 Gen Med | Stage 2 Alt Search Med | Stage 3 Naive `RevB` Med (p99) | Stage 3 Indexed Eager Med | Stage 3 **Lazy100** Med (p99) | Stage 3 **Lazy10** Med | **Lazy100 Speedup** Med / p99 | Alt Candidates Checked (`Naive -> Lazy100 -> Lazy10`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `arguana` | 5,873.0 | 844.8 | 603.2 | 3,880.3 (6,480.6) | 175.9 | **20.6 (50.8)** | 12.5 | **188.4x / 127.6x** | `73,753 -> 1 -> 0` |
| `quora` | 20,778.0 | 100.7 | 1,419.4 | 330.3 (751.6) | 61.7 | **13.0 (65.7)** | 5.5 | **25.4x / 11.4x** | `719,091 -> 21,868 -> 1,471` |
| `trec-covid` | 12,006.7 | 152.3 | 8,818.2 | 4,875.3 (6,601.0) | 162.6 | **16.0 (108.3)** | 6.0 | **304.7x / 61.0x** | `2,845 -> 458 -> 12` |
| `scidocs` | 1,265.0 | 99.2 | 502.0 | 3,880.4 (6,772.5) | 65.9 | **12.3 (25.9)** | 5.4 | **315.5x / 261.5x** | `48,547 -> 830 -> 37` |
| **Multi-Page Phoenix** | **573.2** | **164.6** | **527.9** | **31,050.9 (177,858.4)** | **75.3** | **26.1 (4,166.2)** | **16.6** | **1,189.7x / 42.7x** | `11,504 -> 4,704 -> 4,344` |

**Honest Multi-Page p99 Trade-Off:** On Multi-Page Phoenix, Stage 3 drops from `96%` of total triggered latency (`31.1 ms` vs `1.27 ms` search+gen) down to **`2.0%` at median (`26.1 us`)**. At p99, `Lazy100` is `4.17 ms` (still `42.7x` faster than Naive's `177.9 ms`) because when a query has a multi-token compound span (`phoenix-lexical-qps`, `v2.01`) whose individual sub-tokens all appear separately in a 25-page (`~75 KB`) record without the single-token form, the guard falls back to a zero-allocation streaming contiguous-window scan of raw text to preserve 100% exact compound semantics without storing positional inverted lists. This keeps Guard RAM at `1.5 MB` (vs ~30+ MB for positional postings).

---

## Priority 2: Portable, Corpus-Independent Triggering (`DEVELOPMENT` Only)

### Why Raw `l0_top1 < 30.522` Is Non-Portable (Feature Distributions on DEV)

| Dataset | Queries | `raw_l0_top1` (q25 / med / q75) | `norm_idf_top1` (`top1 / sum_idf`) | `top1_to_top10_ratio` (`s1 / s10`) | `top1_idf_cov` (`[0, 1]`) | `top3_mean_idf_cov` (`[0, 1]`) |
|---|---:|---:|---:|---:|---:|---:|
| `arguana` | 831 | `593.9 / 663.0 / 745.9` | `1.437 / 1.571 / 1.735` | `23.56 / 31.00 / 41.46` | `1.000 / 1.000 / 1.000` | `0.444 / 0.468 / 0.497` |
| `quora` | 8,884 | `20.4 / 29.7 / 43.2` | `0.430 / 0.726 / 1.022` | `1.67 / 2.28 / 3.58` | `0.579 / 0.755 / 1.000` | `0.477 / 0.608 / 0.747` |
| `trec-covid` | 30 | `19.9 / 24.1 / 31.3` | `0.525 / 0.703 / 1.090` | `1.25 / 1.33 / 1.51` | `0.699 / 1.000 / 1.000` | `0.670 / 0.852 / 1.000` |
| `scidocs` | 618 | `11.9 / 16.8 / 22.5` | `0.273 / 0.413 / 0.622` | `1.67 / 2.01 / 2.60` | `0.471 / 0.580 / 0.710` | `0.441 / 0.534 / 0.647` |

Raw BM25F scores span two orders of magnitude (`2.3` to `1,168.4`) across query lengths and corpus sizes (`log N`). In contrast, `top1_idf_cov` (fraction of query content IDF mass matched verbatim in `L0[0]`, strictly in `[0, 1]`) and `top1_to_top10_ratio` (`s_1 / s_10`, dimensionless winner dominance margin) are completely invariant to corpus size, field weight scaling, and BM25F score units:
- **`top1_idf_cov < 0.85`** detects a **lexical vocabulary gap** (top-1 missed >15% of query IDF mass — fires strongly on `scidocs` `89.3%` and vocabulary-gapped `quora` `62.8%`, never on `arguana` `0.0%`).
- **`top1_to_top10_ratio < 1.45`** detects a **crowded/flat literal top-10** with no dominant exact winner (fires on dense multi-relevant topic queries like `trec-covid` where top-1 matches all 3 query words verbatim yet rank 10 is within 1.45x of rank 1, recovering `@100` recall).

### Policy Comparison Across All 4 DEV Corpora (`10,363` Queries, Identical `A123` + `RevB-Strict` Merge Budget)

| Policy | Scale-Inv? | Trigger % (`arg / quo / cov / sci`) | Pooled `ΔHit@10` | Pooled `ΔMRR@10` | Pooled Net `@10` (`rec / disp`) | Pooled `qnp@10` | Pooled Net `@100` | Non-Quora Net `@10` (`arg/cov/sci`) | Non-Quora Net `@100` (`arg/cov/sci`) | Macro `ΔHit@10` / `ΔR@100` |
|---|:-:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `L0_literal` (QPS V2.01) | — | `0 / 0 / 0 / 0` | `0.00000` (`0.75480`) | `0.00000` (`0.57375`) | `0` | `0` | `0` | `0` | `0` | `0 / 0` |
| **`T0_Ref` (`l0_top1 < 30.522`)** | **No** | `0.0 / 52.0 / 70.0 / 87.2` | `+0.01882` | `+0.00208` | `+240` (`256 / 16`) | `846` | `+339` | `+3` (`0 / +2 / +1`) | `+51` (`0 / +39 / +12`) | `+0.00586 / +0.00725` |
| `T_Always_UpperBound` | Yes | `100 / 100 / 100 / 100` | `+0.02152` | `+0.00238` | `+282` (`302 / 20`) | `1,303` | `+492` | `+2` (`0 / +2 / 0`) | `+87` (`0 / +71 / +16`) | `+0.00665 / +0.00972` |
| `T1_NormIdfTop1 < 0.90` | Yes | `0.4 / 64.6 / 63.3 / 88.8` | `+0.01911` | `+0.00212` | **`+245`** (`262 / 17`) | `845` | `+348` | `+3` (`0 / +2 / +1`) | `+44` (`0 / +30 / +14`) | `+0.00595 / +0.00756` |
| `T4_Top1IdfCov < 0.75` | Yes | `0.0 / 49.3 / 40.0 / 80.4` | `+0.01785` | `+0.00198` | `+219` (`230 / 11`) | **`566`** | `+288` | `+3` (`0 / +2 / +1`) | `+35` (`0 / +22 / +13`) | `+0.00558 / +0.00635` |
| `T4_Top1IdfCov < 0.85` | Yes | `0.0 / 62.8 / 43.3 / 89.3` | `+0.01901` | `+0.00210` | `+233` (`245 / 12`) | `686` | `+322` | `+3` (`0 / +2 / +1`) | `+35` (`0 / +22 / +13`) | `+0.00592 / +0.00703` |
| `T8_IdfCov<0.80 \|\| Ratio<1.45` | Yes | `0.0 / 59.7 / 90.0 / 87.4` | `+0.01853` | `+0.00205` | `+229` (`243 / 14`) | `646` | `+349` | `+3` (`0 / +2 / +1`) | **`+56`** (`0 / +43 / +13`) | `+0.00578 / +0.00747` |
| **`T8_IdfCov<0.85 \|\| Ratio<1.45` (Frozen `It3`)** | **Yes** | **`0.0 / 65.3 / 90.0 / 90.3`** | **`+0.01920`** | **`+0.00213`** | **`+236`** (`250 / 14`) | **`701`** | **`+361`** | **`+3`** (`0 / +2 / +1`) | **`+56`** (`0 / +43 / +13`) | **`+0.00598 / +0.00773`** |

### Per-Corpus End-to-End Amortized Latency (`T0_Ref Naive` vs `T0_Ref Fast` vs Frozen `It3`)

| Corpus | `L0_literal` Med / p99 (`us`) | `T0_Ref` Naive Stage3 Med / p99 (`us`) | `T0_Ref` Fast Stage3 Med / p99 (`us`) | **Frozen `It3` (`T8` + FastLazy)** Med / p99 (`us`) | Per-Corpus Retrieval Delta (`It3` vs `T0_Ref`) |
|---|---:|---:|---:|---:|---|
| `arguana` (831 q) | 5,873.0 / 8,674.0 | 5,873.0 / 8,674.0 | 5,873.0 / 8,674.0 | **5,873.0 / 8,674.0** | `0.0%` trig; `+0 @10`, `+0 @100` (structurally inert under `M1_LockTopP`) |
| `quora` (8,884 q) | 20,778.0 / 51,658.0 | 22,175.1 / 53,353.0 | 22,027.1 / 53,044.3 | **22,259.6 / 53,708.3** | `-4` net `@10` (`+233` vs `+237`), **`-143` `qnp@10`** (`669` vs `812`), **`+17` net `@100`** (`+305` vs `+288`), `-2` disp (`11` vs `13`) |
| `trec-covid` (30 q) | 12,006.7 / 23,465.2 | 21,680.3 / 34,417.6 | 17,920.1 / 29,943.4 | **21,364.3 / 29,943.4** | Tied `+2` net `@10`, tied `qnp@10=1`, **`+4` net `@100`** (`+43` vs `+39`), `-4.47 ms` p99 vs Naive |
| `scidocs` (618 q) | 1,265.0 / 2,995.7 | 5,649.0 / 9,718.3 | 1,878.1 / 3,667.3 | **1,890.6 / 3,667.3** | Tied `+1` net `@10`, **`-2` `qnp@10`** (`31` vs `33`), **`+1` net `@100`** (`+13` vs `+12`), **`2.99x` faster total med vs Naive** |

---

## Priority 3: Independent Sealed 48-Case Phoenix Safety Evaluation

Executed **ONCE** after freezing `IT3_CANDIDATE_MANIFEST.json`, with zero tuning after inspection. Zero query overlap with Iteration 0's 36-case suite.

### 48-Case Fresh Phoenix Safety Suite (`phoenix_it3_safety_suite.jsonl`, SHA-256 `dfffac98...c6e74baa231e3e3accc126677`)

| Category | Cases (`Neg / Pos`) | Direct Guard Parity (`Fast` vs `Naive`) | Direct Guard Accuracy | Negative-Trap Unauthorized Admissions Beyond `L0` (`Unguarded / RevB-Ref / It3`) | Positive Controls Retrieved `@10` (`L0 / RevB-Ref / It3`) | End-to-End `It3` Safety OK |
|---|---:|---:|---:|---:|---:|---:|
| `technical_identifier` | 10 (`8 / 2`) | **10 / 10** | **10 / 10** | `0 / 0 / 0` | `0 / 2 / 2` (`+2` recovered) | **10 / 10** |
| `phrase_rewrite` | 10 (`4 / 6`) | **10 / 10** | **10 / 10** | `0 / 0 / 0` | `4 / 6 / 6` (`+2` recovered) | **10 / 10** |
| `numeric_collision` | 10 (`8 / 2`) | **10 / 10** | **10 / 10** | `0 / 0 / 0` | `2 / 2 / 2` | **10 / 10** |
| `semantic_reversal` | 10 (`10 / 0`) | **10 / 10** | **10 / 10** | `0 / 0 / 0` | `0 / 0 / 0` | **10 / 10** |
| `coverage_threshold` | 8 (`8 / 0`) | **8 / 8** | **8 / 8** | **`5 / 0 / 0`** | `0 / 0 / 0` | **8 / 8** |
| **Total** | **48 (`38 / 10`)** | **48 / 48** (`0` mis) | **48 / 48** (`100%`) | **`5 / 0 / 0`** | **`6 / 10 / 10`** (`+4` recovered) | **48 / 48** (`100%`) |

**Key Audit Notes:**
- In the small 48-doc index, unchanged incumbent `L0_literal` already matched 24 of the 38 negative-trap documents via partial verbatim overlap (`M/G >= 0.20`). The **Direct Admission Guard Test** verifies all 48 `(query, target_doc)` pairs independently of `L0` (`38 / 38` negative traps rejected, `10 / 10` positive controls admitted, `0 / 48` mismatches between `FastQueryGuardPlan` and Naive `RevB-Strict`).
- On the 14 negative traps NOT retrieved by `L0_literal`, `Unguarded` leaked **`5 / 14`** (`it3_cov_01, it3_cov_02, it3_cov_04, it3_cov_05, it3_cov_06`), whereas both `RevB-Strict` and frozen `It3` admitted **`0 / 14`**.
- On the 10 positive controls, frozen `It3` newly recovered all **`4 / 4`** cases missed by `L0_literal`: `it3_tech_09` (`bonsai-policy-engine -> bonsai_policy_engine + OOM`), `it3_tech_10` (`--max-candidate-pool -> max_candidate_pool + aborted`), `it3_phrase_05` (`shut down -> terminated`), and `it3_phrase_06` (`out of memory -> oom`).
- Exact top-100 parity between frozen `It3` and `RevB-Strict` held on **`48 / 48`** cases.

### Legacy 36-Case Iteration 0 Suite Regression (`phoenix_dev_adversarial_suite.jsonl`)
- Exact parity mismatches on triggered cases (`It3` vs `RevB-Strict`): **`0 / 36`**.
- Unauthorized admissions on the 28 `REJECT` / `BYPASS_PROTECTED_ID` traps: **`0 / 28`** (vs `3` unauthorized leaks under `Unguarded`).
- Preserves both legitimate `ALLOW_PHRASE_ROUTE` phrase recoveries (`2 / 2`, matching `RevB-Strict`).

---

## Frozen Candidate Manifest & Lineage Hashes

| Artifact | Path | SHA-256 |
|---|---|---|
| Frozen Candidate Manifest | `experiments/phoenix-contextual-retrieval-03/IT3_CANDIDATE_MANIFEST.json` | `3dcb84fe31d5965e75f566dc71e69cdae2c4d83a8217a1916ea70798b7139829` |
| Iteration 3 Core Library | `experiments/phoenix-contextual-retrieval-03/qps_it3_eval/src/lib.rs` | `fd8ce38555d8c3064dd393ff901769703a739f033d73b00feb1bb43f19574e6d` |
| DEV Benchmark Binary | `experiments/phoenix-contextual-retrieval-03/qps_it3_eval/src/bin/it3_dev_bench.rs` | `539c62eeecb643c3e3468ac2e80272444d2320eba221a40d4749574e4e7ba784` |
| DEV Benchmark Results | `experiments/phoenix-contextual-retrieval-03/results/it3_dev_bench.json` | `eed9090383a056488e150646938ef1ea595d02745ad3d48daf73d8d70e1f3b77` |
| Sealed 48-Case Safety Suite | `experiments/phoenix-contextual-retrieval-03/phoenix_it3_safety_suite.jsonl` | `dfffac9818c8a2977afae6884714d897f65ba92c6e74baa231e3e3accc126677` |
| Independent Safety Results | `experiments/phoenix-contextual-retrieval-03/results/it3_independent_safety_eval.json` | `8c62e134d9457e5f92de574730596f2379326a3f933953ba3043be90d5798b52` |
| Reference Iteration 2 Manifest | `experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_REVB_MANIFEST.json` | `372564b51074dd0b7c493bea6bcebbb383a66021113e5314e104298b1c0d67b7` |

---

## Remaining Open Trade-Offs & Recommended Next Decision

1. **Ready for Independent Review / Optional Qualification Authorization:** `It3_FastLazy_StrictRevB_PortableCovOrMargin` preserves `RevB-Strict`'s exact safety semantics (verified `0 / 10,363` DEV parity mismatches and `48 / 48` on the fresh independent safety suite), eliminates Stage 3 scanning bottlenecks (`25x–1,190x` median Stage 3 speedups across short, abstract, and multi-page Phoenix records), replaces the raw `30.522` constant with a dimensionless trigger that cuts `qnp@10` by `-17.1%` and raises pooled `@100` (`+22`) and non-Quora `@100` (`+5`) gains.
2. **Optional Quora Latency vs. Recall Choice:** If lower Quora trigger rate (`~59.7%` vs `65.3%`) and even lower `qnp@10` (`646` vs `701`) are preferred over `+7` Quora net `@10` (`+226` vs `+233`), `T8_Comp_IdfCov0.80_Or_Ratio1.45` keeps identical non-Quora performance (`+3 @10`, `+56 @100`).
3. **Long-Paragraph Retrieval (`arguana`):** Because `M1_LockTopP` with `scale = 0.50` is structurally inert when `L0` scores come from 128-term paragraphs while distilled alternates have ~10–14 terms, improving long-paragraph retrieval is an independent future research question (separate from Iteration 3's guard optimization and portable triggering).
4. **Partitions Remain Protected:** `VALIDATION` remains closed (historical only); `HELD_OUT` remains unopened and unspent.

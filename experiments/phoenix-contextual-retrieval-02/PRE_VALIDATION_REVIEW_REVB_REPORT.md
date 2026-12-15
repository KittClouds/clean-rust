# Phoenix / QPS Iteration 2 — Pre-Validation Independent Review Response & `RevB` Engineering Report

**Qualification Determination:** **`B` — A revised, separately frozen candidate (`QPS_V2.01_plus_Frozen_A123_Guarded_M1_RevB`) is preferable.**  
**Partition & Boundary Status:** **`VALIDATION` remains closed. `HELD_OUT` remains closed.** `phoenix-native/` (`phoenix-lexical-qps` V2.01) is completely unmodified (`git diff` empty).  
**Original Freeze Immutability:** The original V1 frozen candidate ([FROZEN_CANDIDATE_MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_MANIFEST.json), SHA-256 `317c25501bd65652e30d808bd12f2fa3e66f86297a16891c1927e07845c21bdf`), [FROZEN_CANDIDATE_DEV_REPORT.md](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_DEV_REPORT.md) (`95056197faeacb0e3b45fefccf5a942bf3fca7f5fe3fb7e1a2d8823128f649c1`), and all 22 V1 dependency hashes (including [src/lib.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/lib.rs) and [frozen_candidate_eval.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/bin/frozen_candidate_eval.rs)) are preserved **100% unchanged on disk** and evaluated as an immutable comparison arm.  
**New `RevB` Frozen Manifest:** [FROZEN_CANDIDATE_REVB_MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_REVB_MANIFEST.json)

---

## 1. Audit of `BioConsistent` Disease-Token Handling

### 1.1 Code Inspection Findings ([src/lib.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/lib.rs#L39-L49), [src/lib.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/lib.rs#L1141-L1274))

In the original V1 freeze (`src/lib.rs`), `NAMED_DISEASE_TOKENS` was defined as a flat, unscoped token slice:
```rust
pub const NAMED_DISEASE_TOKENS: &[&str] = &[
    "covid", "19", "sars", "cov2", "cov", "2", "coronavirus", "2019", "ncov",
];
```
Inspecting `extract_orig_protected_tokens` (`src/lib.rs:1141-1156`), `doc_covers_protected` (`src/lib.rs:1180-1274`), `validate_alternate_query` (`src/lib.rs:361-436`), and `distill_with_phrase_rewrites` (`src/lib.rs:1064-1073`) confirmed **all three vulnerabilities**:

1. **Bare numeric tokens (`2`, `19`, `2019`) activate disease-alias mode for unrelated queries:**
   - In `extract_orig_protected_tokens`, `is_named_disease_token(&t.token)` returns `true` for any query containing `"2"`, `"19"`, or `"2019"`—whether standalone (`"2019"`, `"phase 2"`) or split from a dotted/hyphenated version or identifier (`"v1.2"` $\to$ `["v1", "2"]`, `"UB-19"` $\to$ `["ub", "19"]`).
   - In `doc_covers_protected` (`src/lib.rs:1207`), `mode == GuardMode::BioConsistent && orig_has_disease && is_named_disease_token(pt)` removes `"2"`, `"19"`, and `"2019"` from `need_indices` (mandatory verbatim tokens) and collapses them into `need_disease_group = true`.
2. **Bare numeric tokens (`2`, `19`, `2019`) satisfy disease coverage in unrelated candidate documents:**
   - In `doc_covers_protected` (`src/lib.rs:1250`), `token_is_named_disease_ci(raw_tok)` returns `true` whenever a candidate document contains `"2"`, `"19"`, or `"2019"`. Even for a genuine `"COVID-19"` query, any non-biomedical document containing `"Chapter 2"` or `"2019"` sets `saw_disease_in_doc = true`.
3. **Exact version, year, and numerical matching is weakened, including inside mixed queries:**
   - Because `"2"`, `"19"`, and `"2019"` are treated as interchangeable members of `NAMED_DISEASE_TOKENS`, a query for `"release v1.2"` (`orig_prot = ["v1", "2"]`) accepts a document with `"release v1.4 ... updated in 2019"`; a query for `"logs from 2019"` accepts a document with `"2 failed login attempts in 2024"`; a query for `"UB-19"` accepts a document with `"UB-44 uses 2 head parameters"`; and a mixed query `"COVID-19 vaccine efficacy in phase 2 trial"` accepts `"SARS-CoV-2 vaccine efficacy in phase 3 clinical trial"` (both because V1 exempts `"2"` and because `"2"` inside `"SARS-CoV-2"` in the document could double-count unless masked).

### 1.2 Scoped Biomedical Predicate Repair ([src/rev_b_safety.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs#L162-L210), [src/rev_b_safety.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs#L403-L558))

In `RevB` ([src/rev_b_safety.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs)):
- **Query-side scoping (`mark_explicit_biomedical_spans`):** A token position `i` is marked `in_bio_span = true` **if and only if** it belongs to a contiguous multi-token biomedical expression (`["covid", "19"]`, `["sars", "cov", "2"]`, `["sars", "cov2"]`, `["2019", "ncov"]`) or an unambiguous standalone biomedical token (`"covid"`, `"coronavirus"`, `"cov2"`, `"ncov"`). Any `"2"`, `"19"`, or `"2019"` outside those exact expressions has `in_bio_span = false` and is placed in `non_bio_protected_tokens` (unconditionally required verbatim).
- **Document-side scoping & non-double-counting (`compute_doc_biomedical_mask`):** Biomedical coverage in a candidate document is satisfied **only** by an explicit biomedical expression (`["covid", "19"]`, `["sars", "cov", "2"]`, `["sars", "cov2"]`, `["2019", "ncov"]`, or `"covid" | "coronavirus" | "cov2" | "ncov"`), never by bare `"2"`, `"19"`, `"2019"`, `"sars"`, or `"cov"`. Furthermore, every token in `non_bio_protected_tokens` must match a document token at an index `idx` where `!doc_bio_mask[idx]`, preventing the `"2"` inside `"SARS-CoV-2"` from satisfying an unrelated `"phase 2"` or `"v1.2"` requirement.
- **Generator scoping (`gen_a123_combined_rev_b`):** `allow_named_disease_aliases` in `distill_with_phrase_rewrites` is enabled solely when `profile.has_explicit_bio_mention == true`.
- **Scientific boundary preserved:** `A3_Phrase_Term_Bio` and `BioConsistentScoped` are strictly a lexical retrieval equivalence mechanism, never a factual identity assertion.

### 1.3 Targeted Counterexample Reproductions (Real Rust Guard: V1 vs `RevB`)

From [rev_b_dev_comparison.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/rev_b_dev_comparison.json#L20-L214):

| Counterexample ID | Query | Candidate Document | Expected | V1 `BioConsistent` | `RevB` `BioConsistentScoped` | `RevB` `StrictRevB` |
| --- | --- | --- | :---: | :---: | :---: | :---: |
| `bio_ce_01_version_v1_2_vs_2019` | `"Verify kernel ABI compatibility for release v1.2 in router"` | `"Kernel ABI compatibility for release v1.4 in router updated in 2019."` | `REJECT` (`false`) | `true` **(FAIL)** | **`false` (PASS)** | **`false` (PASS)** |
| `bio_ce_02_year_2019_vs_bare_2` | `"Audit security incident logs from 2019 for authentication gateway"` | `"Authentication gateway incident log: 2 failed login attempts in 2024."` | `REJECT` (`false`) | `true` **(FAIL)** | **`false` (PASS)** | **`false` (PASS)** |
| `bio_ce_03_id_ub19_vs_ub44_and_2` | `"Verify head parameters for UB-19 in router"` | `"UB-44 uses 2 head parameters in router."` | `REJECT` (`false`) | `true` **(FAIL)** | **`false` (PASS)** | **`false` (PASS)** |
| `bio_ce_04_covid19_query_vs_unrelated_doc_with_2` | `"what is the origin of COVID-19"` | `"Chapter 2 describes the origin of distributed consensus protocols."` | `REJECT` (`false`) | `true` **(FAIL)** | **`false` (PASS)** | **`false` (PASS)** |
| `bio_ce_05_mixed_covid19_and_phase_2_trial` | `"COVID-19 vaccine efficacy in phase 2 trial"` | `"SARS-CoV-2 vaccine efficacy in phase 3 clinical trial."` | `REJECT` (`false`) | `true` **(FAIL)** | **`false` (PASS)** | **`false` (PASS)** |
| `bio_ce_06_genuine_covid19_to_sars_cov_2_positive` | `"what is the origin of COVID-19"` | `"Genetic analysis of SARS-CoV-2 origin and coronavirus transmission."` | `ADMIT` (`true`) | `true` (PASS) | **`true` (PASS)** | `false` *(no alias)* |

---

## 2. Structural Coverage-Floor Bypass & Punctuation-Bearing Identifiers

### 2.1 Diagnosis of `phx_dev_16` and the Underlying Failure Mechanism

In QPS V2.01 ([phoenix-lexical-qps/src/index.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/src/index.rs#L1717-L1724)), a candidate document must satisfy:
$$\frac{M_{\text{matched}} \text{ as f32}}{G \text{ as f32}} \ge \text{coverage\_floor} \;(0.20_{\text{f32}}) \implies M_{\min}(G) = \lceil 0.20 \cdot G \rceil$$
For `phx_dev_16` (`"Which module depends on phoenix-lexical-qps?"`, $G_{\text{orig}} = 7$ groups: `["which", "module", "depends", "on", "phoenix", "lexical", "qps"]`), `L0_literal` requires $M_{\min}(7) = 2$ matched groups ($1/7 = 0.1429 < 0.20$), so `"phoenix-memory-coordinator supports UI rendering."` (matching only `"phoenix"`) is rejected by `L0_literal`.

Two distinct failures allowed `phx_dev_16` through V1:
1. **Structural denominator reduction (`coverage_floor` shortening bypass):** Shortening from $G_{\text{orig}} = 7 \to G_{\text{alt}} = 5$ (`"module depends phoenix lexical qps"`) reduced the required match count from $M_{\min}(7) = 2$ to $M_{\min}(5) = 1$ ($1/5 = 0.20 \ge 0.20$). The same structural bypass occurs at $G_{\text{orig}} \in [6, 10] \to G_{\text{alt}} \le 5$ ($2 \to 1$ required match) and $G_{\text{orig}} \in [11, 15] \to G_{\text{alt}} \in [6, 10]$ ($3 \to 2$ required matches), **even on plain-English queries containing zero identifiers** (`cov_ce_02`, `cov_ce_03`).
2. **Unprotected punctuation-bearing & compound identifiers:** V1's `qps_tokenize_with_protection` (`src/lib.rs:301-335`) trimmed leading `-`/`.` and only checked `span.chars().any(|c| c.is_ascii_digit() || c == '_')`. It therefore left multi-segment kebab-case crate names (`phoenix-lexical-qps`), 2-segment technical crates (`serde-json`), CLI flags (`--coverage-floor`), and dotted filenames (`score.rs`) completely unprotected (`protected = false`), and checked multi-token IDs like `UB-44` (`["ub", "44"]`) as an unordered bag of sub-tokens across unrelated clauses (`"UB-12 ... 44 worker threads"`).

### 2.2 Two Independent Structural Defenses in `RevB`

1. **Complete Punctuation-Bearing & Contiguous Compound Identifier Guard ([src/rev_b_safety.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs#L219-L401), [src/rev_b_safety.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs#L444-L472)):**
   - `analyze_query_protection` protects and records contiguous `ProtectedCompoundSpan`s for:
     - **CLI flags/options:** spans starting with `-` or `--` followed by an ASCII letter (`--coverage-floor`, `-v`).
     - **Dotted technical identifiers / filenames / versions:** spans with internal `.` where a digit/underscore is present or all segments have length $\ge 2$ (`score.rs`, `Cargo.toml`, `v1.2`, `V2.01`; excluding single-letter natural-language initialisms like `U.S.` or `a.m.`).
     - **Kebab-case identifiers & Rust crate names:** 3+ segment alphabetic hyphenated spans without English stopword connectors (`phoenix-lexical-qps`, `phoenix-memory-coordinator`, `my-custom-crate`; excluding natural-language phrases with stopwords like `state-of-the-art` or `out-of-memory`) and 2+ segment hyphenated spans containing technical/crate stems (`serde-json`, `phoenix-native`, `tokio-util`, `qps-index`; excluding audited `PHRASE_RULES` pairs like `after-tax` or `self-driving`).
     - **Upper-prefix + digit/underscore compound IDs:** `UB-44`, `UB-19`, `PR-1842`, `FF-LFM3-09`.
   - `doc_tokens_cover_compound_span` requires every multi-token `ProtectedCompoundSpan` `[t_1, ..., t_m]` to appear in the candidate document as a **contiguous token sequence** `[t_1, ..., t_m]` (or underscore-joined `t_1_..._t_m` / concatenated `t_1...t_m`), blocking split-clause false matches (`"UB-12 ... 44 worker threads"`).
2. **Deterministic Original-Query Coverage Invariant ([src/rev_b_safety.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs#L563-L734)):**
   - For an original query with $G_{\text{orig}}$ groups, QPS V2.01 requires $M_{\min}(G_{\text{orig}}) = \min\{m \mid (m \text{ as f32}) / (G_{\text{orig}} \text{ as f32}) \ge 0.20_{\text{f32}}\}$ matched groups.
   - We evaluated two deterministic variants in `doc_meets_orig_coverage_floor`:
     - **`OrigCovMode::RewriteCredit` (Selected for `RevB`):** Counts verbatim original query groups matched in the document ($M_{\text{verbatim}}$), plus credits unmatched original groups ($M_{\text{rewrite\_credit}}$) **only when the candidate document actually contains a generated non-original rewrite token** (`alt_new_tokens`) that replaced those groups (1 group for a matched morphological sibling sharing `conservative_stem`; 2–3 groups for a matched audited `A3` phrase replacement token such as `"oom"` for `"out of memory"` or `"aborted"` for `"gave up"`). For pure shortening (`A2_Salient_Distill`) or when the document does not contain the substituted rewrite token (e.g. `phx_dev_16`), $M_{\text{rewrite\_credit}} = 0$ and the document must satisfy $M_{\text{verbatim}} \ge M_{\min}(G_{\text{orig}})$.
     - **`OrigCovMode::BlanketVerbatim` (Diagnostic):** Requires $M_{\text{verbatim}} \ge M_{\min}(G_{\text{orig}})$ with zero credit for phrase or morphological rewrites.

### 2.3 Counterexample Reproductions & Phrase-Rewrite Recall Comparison

From [rev_b_dev_comparison.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/rev_b_dev_comparison.json#L215-L414) and [rev_b_dev_comparison.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/rev_b_dev_comparison.json#L1771-L1871):

| Counterexample ID | Failure Mechanism Tested | Query | Candidate Document | V1 `BioConsistent` | `RevB` (`ProtGuard` / `OrigCov`) | `RevB` Final |
| --- | --- | --- | --- | :---: | :---: | :---: |
| `cov_ce_01_phx_dev_16_kebab_crate` | 7->5 group shortening + 3-segment kebab crate `phoenix-lexical-qps` | `"Which module depends on phoenix-lexical-qps?"` | `"phoenix-memory-coordinator supports UI rendering."` | `true` **(FAIL, rank 3)** | `Prot=false`, `Cov=false` | **`false` (PASS)** |
| `cov_ce_02_plain_english_6_to_4_shortening_bypass` | Underlying 6->4 group shortening with **zero IDs** ($1/6 < 0.20 \to 1/4 \ge 0.20$) | `"Which service depends on memory allocation?"` | `"Shared memory buffer pools improve rendering throughput."` | `true` **(FAIL)** | `Prot=true`, `Cov=false` | **`false` (PASS)** |
| `cov_ce_03_plain_english_11_to_5_shortening_bypass` | Underlying 11->5 group shortening with **zero IDs** ($2/11 < 0.20 \to 2/5 \ge 0.20$) | `"What are the best ways to reduce tail latency in routers?"` | `"Core routers drop packets when queue latency spikes."` | `true` **(FAIL)** | `Prot=true`, `Cov=false` | **`false` (PASS)** |
| `cov_ce_04_two_segment_rust_crate_serde_json` | 2-segment technical crate `serde-json` vs `serde-yaml` | `"Where is serde-json configured in workspace?"` | `"Workspace manifest configures serde-yaml and bincode serialization."` | `true` **(FAIL)** | `Prot=false`, `Cov=true` | **`false` (PASS)** |
| `cov_ce_05_cli_flag_coverage_floor` | CLI flag `--coverage-floor` vs `--coverage-exponent ... floor` | `"How does --coverage-floor affect candidate pruning?"` | `"Candidate pruning uses --coverage-exponent above floor threshold."` | `true` **(FAIL)** | `Prot=false`, `Cov=true` | **`false` (PASS)** |
| `cov_ce_06_dotted_filename_score_rs` | Dotted filename `score.rs` vs `score.py ... rs` | `"Where is score.rs invoked during positional reranking?"` | `"Positional reranking benchmark script score.py plots rs latency."` | `true` **(FAIL)** | `Prot=false`, `Cov=true` | **`false` (PASS)** |
| `cov_ce_07_split_compound_ub44_across_clauses` | Split compound `UB-44` across `"UB-12 ... 44 worker threads"` | `"Verify head parameters for UB-44 in router."` | `"Router table UB-12 was benchmarked across 44 worker threads."` | `true` **(FAIL)** | `Prot=false`, `Cov=true` | **`false` (PASS)** |

**Measured Recall Cost of Blanket Verbatim vs Rewrite-Credited Original Coverage:**
- On the 36-case adversarial suite, **`OrigCovMode::BlanketVerbatim` loses `2 / 8` positive cases (`8/8 -> 6/8`, losing 100% of the phrase-route discoveries over `L0_literal`)**:
  - `phx_dev_06` (`"Which workers failed out of memory?"`, $G_{\text{orig}} = 6$, $M_{\min} = 2$ vs `"Two inference workers exited with OOM on the 36-premise batch."`): only 1 verbatim original token (`"workers"`) appears in the target document alongside `"OOM"` (replacing the 3-group phrase `"out of memory"`). `BlanketVerbatim` rejects the target document ($1/6 < 0.20$), whereas `RewriteCredit` credits `"oom"` and preserves rank 1!
  - `phx_dev_08` (`"Find runs that gave up due to timeout."`, $G_{\text{orig}} = 8$, $M_{\min} = 2$ vs `"Worker 4 aborted after exceeding the 30s deadline."`): 0 verbatim original tokens appear in the target document alongside `"aborted"` (replacing `"gave up"`). `BlanketVerbatim` rejects the target document ($0/8 < 0.20$), whereas `RewriteCredit` credits `"aborted"` and preserves rank 1!
- On the `10,363` BEIR `DEVELOPMENT` queries, `BlanketVerbatim` also loses an additional **`-5` relevant hits at `@100`** (`+347 -> +342`) relative to `RewriteCredit`.

---

## 3. Audit of Portability, Source Provenance, Trigger Scaling, and `@100` Reconciliation

### 3.1 Corpus Lexicon Provenance & Lifecycle Against a Changing Phoenix Corpus

1. **Zero Query or Label Leakage Verified:**
   - Inspecting [build_lexicon_and_alternates.py](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/build_lexicon_and_alternates.py#L101-L154) and [partition_manifest.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-00/artifacts/partition_manifest.json#L24-L125) confirms `load_or_build_corpus_lexicon()` reads **only** `manifest["selected_corpora"][ds_name]["corpus_path"]` (`D:\phoenix-evals\beir\screen-candidates\<ds>\corpus.jsonl` across `arguana`, `quora`, `scidocs`, and `trec-covid`: `728,594` unlabeled corpus documents total).
   - It never reads `queries.jsonl`, `qrels/*.tsv`, `dev_queries_and_qrels.json`, or any `VALIDATION` or `HELD_OUT` query or qrel files.
2. **Lifecycle Against a Changing Phoenix Corpus:**
   - Every quantity in `DatasetLexicon` (`n_docs`, `df[term]` for `df >= 2`, smoothed `idf[term] = ln((n_docs + 1)/(df + 1)) + 1`, and inflectional stem buckets `stems[conservative_stem(term)]` for `df >= 5`) is a **pure deterministic function of the indexed corpus vocabulary and posting-list lengths** (`posting_ranges[term_id].len` in `QpsIndex`).
   - In a mutable Phoenix deployment, the lexicon is not an external static training artifact: it is derived or rebuilt automatically as part of each `QpsIndex` snapshot/segment build or compaction cycle, updating `df`, `idf`, and inflectional sibling buckets atomically with the index generation. The JSON file `cache/corpus_lexicon.json` (`fbc5250ea8a9051ed816731f456842dc46eac08712cfc6e453f1dcc3334de9cc`) is pinned solely for reproducible benchmark evaluation against the frozen BEIR corpora.

### 3.2 Pooled Raw-Score Trigger (`l0_top1 < 30.522`) Portability Analysis

Per instructions, the frozen trigger threshold `30.522` was **not retuned**. Analyzing `l0_top1` raw scores and per-group normalized scores (`l0_top1 / G_orig`) across all `10,363` DEV queries ([rev_b_dev_comparison.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/rev_b_dev_comparison.json#L415-L698)) explains the exact cross-corpus and query-length behavior:

| Scope / Bucket | Queries (`% of DEV`) | Triggered (`Rate`) | Raw `l0_top1` (`min / q25 / med / q75 / max`) | Normalized `l0_top1 / G_orig` (`q25 / med / q75`) | V1 Bio Net `@10` / `@100` | `RevB` Bio Net `@10` / `@100` | `RevB` Strict Net `@10` / `@100` |
| --- | ---: | ---: | --- | --- | ---: | ---: | ---: |
| **By Corpus:** `arguana` | 831 (`8.02%`) | `0` (`0.00%`) | `295.82 / 593.85 / 663.01 / 745.92 / 1168.43` | `4.761 / 5.464 / 6.138` | `+0 / +0` | `+0 / +0` | `+0 / +0` |
| **By Corpus:** `quora` | 8,884 (`85.73%`) | `4,622` (`52.03%`) | `3.70 / 20.43 / 29.69 / 43.23 / 233.46` | `2.255 / 3.649 / 5.331` | `+238 / +289` | **`+237 / +288`** | `+237 / +288` |
| **By Corpus:** `trec-covid` | 30 (`0.29%`) | `21` (`70.00%`) | `11.67 / 19.94 / 24.06 / 31.32 / 37.60` | `1.680 / 2.117 / 3.202` | `+4 / +47` | **`+4 / +47`** | `+2 / +39` |
| **By Corpus:** `scidocs` | 618 (`5.96%`) | `539` (`87.22%`) | `2.33 / 11.87 / 16.82 / 22.45 / 96.69` | `1.207 / 1.769 / 2.646` | `+1 / +13` | **`+1 / +12`** | `+1 / +12` |
| **By Length:** `1..=4` groups | 376 (`3.63%`) | `209` (`55.59%`) | `5.92 / 19.20 / 28.29 / 38.75 / 66.75` | `4.939 / 7.940 / 10.148` | `+18 / +13` | **`+18 / +13`** | `+18 / +13` |
| **By Length:** `5..=8` groups | 4,005 (`38.65%`) | `2,215` (`55.31%`) | `3.66 / 20.99 / 28.69 / 39.89 / 118.62` | `3.107 / 4.283 / 5.881` | `+146 / +194` | **`+146 / +194`** | `+146 / +197` |
| **By Length:** `9..=15` groups | 4,365 (`42.12%`) | `2,343` (`53.68%`) | `2.33 / 18.69 / 28.75 / 43.92 / 193.14` | `1.701 / 2.715 / 4.253` | `+76 / +133` | **`+76 / +132`** | `+74 / +121` |
| **By Length:** `16..=25` groups | 703 (`6.78%`) | `377` (`53.63%`) | `3.70 / 15.19 / 27.64 / 69.17 / 219.57` | `0.846 / 1.434 / 3.817` | `+2 / +9` | **`+1 / +8`** | `+1 / +8` |
| **By Length:** `26..=64` groups | 89 (`0.86%`) | `38` (`42.70%`) | `5.06 / 16.74 / 40.20 / 119.14 / 450.90` | `0.594 / 1.397 / 4.176` | `+1 / +0` | **`+1 / +0`** | `+1 / +0` |
| **By Length:** `65..=128` groups | 825 (`7.96%`) | `0` (`0.00%`) | `329.02 / 595.32 / 664.55 / 746.15 / 1168.43` | `4.759 / 5.449 / 6.128` | `+0 / +0` | `+0 / +0` | `+0 / +0` |

**Root Cause of Portability Limitation:**
1. **Unnormalized Additive Group Scoring & Quora Domination:** QPS V2.01 sums BM25F group scores across all matched query groups and multiplies by `coverage_factor(coverage, 2.0)`. Because `quora` constitutes `85.73%` (`8,884 / 10,363`) of the pooled DEV set, the global median `30.522` reflects `quora`'s 5–12 token question length (`quora` median = `29.691`).
2. **Why `arguana` never triggers (`0 / 831`):** `arguana` queries are paragraph-length debate arguments (`65..=128` query groups). Even with moderate per-group score (`median l0_top1 / G_orig = 5.464`), summing over ~120 groups produces a minimum raw `l0_top1` of **`295.823`** (`median = 663.011`), almost 10x above `30.522`.
3. **Why `scidocs` triggers on `87.22%` (`539 / 618`) with modest gain (`+1` net `@10`, `+12` net `@100`):** `scidocs` queries are 8–15 token paper titles matched against scientific abstracts where relevant cited papers typically match only 2–4 title terms. Multiplying the lexical sum by $(M / G_{\text{orig}})^2$ depresses `scidocs` raw `l0_top1` to a median of **`16.819`** (`q75 = 22.451 < 30.522`), causing `87.22%` of queries to trigger even though most missed `scidocs` citations require topical/citation graph similarity rather than lexical distillation (`+3.59 ms` median latency overhead on `scidocs` for `+1` `@10` / `+12` `@100`).

### 3.3 Exact Reconciliation of the One-Document Rust/Python `@100` Difference

From [rev_b_dev_comparison.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/rev_b_dev_comparison.json#L5-L19):
- In Round 1 ([qps_alt_eval/src/main.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/main.rs#L817)), `q50` was computed dynamically in memory as the exact `f32` median array element `top1_scores[5181] = 30.52189_f32` (and printed in log output via `{:.3}` as `30.522`).
- Under Round 1's strict inequality `q.l0_top1_score < q50` (`< 30.52189`), the median query itself—**`quora` `query_id = "56903"`** (`"Why do you think Indian government has demolished RS 500 and RS 1000 notes?"`, `l0_top1_score = 30.52189_f32`)—evaluated `30.52189 < 30.52189` as **`false`** and did not trigger.
- Under the Freeze Authorization's 3-decimal constant `FROZEN_TRIGGER_L0_TOP1_LT = 30.522_f32`, `30.52189 < 30.522` evaluates to **`true`**, triggering `M1_LockTopP` on `quora` query `56903`. On that single query, admitting 1 alternate `qnp` document into top-100 (`qnp@100: 12,372 -> 12,373`) pushes 1 rank-100 `L0` relevant document (**`doc_id = "211804"`**) from rank 100 to rank 101 (`displaced_l0_at_100: 51 -> 52`, `rel@100: 13,843 -> 13,842`).
- None of the `167` `arguana` Python-set vs Rust-order single-digit ordering diffs ever trigger (`0 / 831`). Thus `quora` query `56903` accounts for 100% of the 1-document `@100` difference.

---

## 4. Complete `DEVELOPMENT`-Only Engineering Comparison (`10,363` Queries & `36` Adversarial Cases)

### 4.1 Aggregate BEIR `DEVELOPMENT` Comparison (`10,363` Queries)

From [rev_b_dev_comparison.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/rev_b_dev_comparison.json#L849-L1770):

| Comparison Arm | Triggered | Rel `@10` (`+Rec / -Disp = Net`) | `qnp@10` | Rel `@100` (`+Rec / -Disp = Net`) | `qnp@100` | `Hit@10` | `Rec@10` | `Rec@32` | `Rec@100` | `MRR@10` | Rejected / Checked (`Prot` / `OrigCov`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `L0_literal` (Incumbent) | 0 | `9,586` (`+0 / -0 = +0`) | 0 | `13,489` (`+0 / -0 = +0`) | 0 | 0.754801 | 0.684891 | 0.769489 | 0.830491 | 0.573754 | `0 / 0` (`0 / 0`) |
| `Rust_A123_Unguarded` | 5,182 | `9,828` (`+260 / -18 = +242`) | 886 | `13,842` (`+405 / -52 = +353`) | 12,373 | 0.773811 | 0.704382 | 0.789618 | 0.849611 | 0.575858 | `0 / 0` (`0 / 0`) |
| `Original_Frozen_V1_BioConsistent` *(Immutable V1)* | 5,182 | `9,829` (`+259 / -16 = +243`) | 862 | `13,838` (`+402 / -53 = +349`) | 12,000 | 0.773714 | 0.704333 | 0.789566 | 0.849520 | 0.575848 | `18,043 / 27,907` (`18,043 / 0`) |
| `Original_V1_Strict` *(Immutable V1 Strict)* | 5,182 | `9,827` (`+257 / -16 = +241`) | 862 | `13,830` (`+389 / -48 = +341`) | 11,972 | 0.773714 | 0.704333 | 0.789567 | 0.849518 | 0.575848 | `18,336 / 27,907` (`18,336 / 0`) |
| `RevB_BioConsistentScoped_IDOnly` *(Ablation: Repairs 1+2)* | 5,182 | `9,829` (`+259 / -16 = +243`) | 861 | `13,838` (`+402 / -53 = +349`) | 11,995 | 0.773714 | 0.704333 | 0.789566 | 0.849520 | 0.575848 | `18,793 / 28,537` (`18,793 / 0`) |
| **`RevB_BioConsistentScoped_OrigCov_RewriteCredit` (Primary `RevB`)** | **5,182** | **`9,828` (`+258 / -16 = +242`)** | **846** | **`13,836` (`+400 / -53 = +347`)** | **11,359** | **0.773618** | **0.704285** | **0.789542** | **0.849453** | **0.575837** | **`82,353 / 414,556` (`18,793 / 63,560`)** |
| `RevB_BioConsistentScoped_OrigCov_BlanketVerbatim` *(Blanket Diag)* | 5,182 | `9,828` (`+258 / -16 = +242`) | 829 | `13,831` (`+395 / -53 = +342`) | 10,365 | 0.773618 | 0.704285 | 0.789517 | 0.849338 | 0.575837 | `102,056 / 414,556` (`18,793 / 83,263`) |
| **`RevB_Strict_OrigCov_RewriteCredit` (`RevB-Strict`)** | **5,182** | **`9,826` (`+256 / -16 = +240`)** | **846** | **`13,828` (`+387 / -48 = +339`)** | **11,331** | **0.773618** | **0.704285** | **0.789542** | **0.849451** | **0.575837** | **`82,643 / 414,556` (`19,083 / 63,560`)** |

**Recall Sacrificed for Structural Safety:**
- **Repairs 1 + 2 (`RevB_BioConsistentScoped_IDOnly`):** Sacrifices **`0` relevant hits at `@10` and `0` at `@100`** (`+243` net `@10`, `+349` net `@100`) while rejecting `+750` additional protected-ID mismatch candidates (`18,043 -> 18,793`).
- **Adding Repair 3 (`RevB_BioConsistentScoped_OrigCov_RewriteCredit`):** Enforcing the deterministic original-query coverage invariant (`>= 0.20` with rewrite credit) rejects **`63,560` low-coverage shortened-query candidates** across `2,592` queries, cutting `qnp@10` by **`-16`** (`862 -> 846`) and `qnp@100` by **`-641`** (`12,000 -> 11,359`) while sacrificing only **`1` relevant hit at `@10` (`+243 -> +242`, retaining `99.59%` of V1's net gain and `100.00%` of the pre-guard `+242` target)** and **`2` relevant hits at `@100` (`+349 -> +347`, retaining `99.43%`)**!

### 4.2 Per-Corpus Breakdown Across Key Comparison Arms

| Corpus (`Queries`, `Trig`) | Arm | Rel `@10` (`+Rec / -Disp = Net`) | `qnp@10` | Rel `@100` (`+Rec / -Disp = Net`) | `qnp@100` | `Hit@10` | `Rec@10` | `Rec@100` | `MRR@10` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **`arguana`** (`831`, `0`) | `L0` / `V1` / `RevB` / `RevB-Strict` | `452` (`+0 / -0 = +0`) | 0 | `695` (`+0 / -0 = +0`) | 0 | 0.543923 | 0.543923 | 0.836342 | 0.167483 |
| **`quora`** (`8,884`, `4,622`) | `L0_literal` | `8,535` (`+0 / -0 = +0`) | 0 | `10,695` (`+0 / -0 = +0`) | 0 | 0.794912 | 0.738443 | 0.868341 | 0.633412 |
| | `Original_Frozen_V1_BioConsistent` | `8,773` (`+251 / -13 = +238`) | 827 | `10,984` (`+299 / -10 = +289`) | 11,189 | 0.816862 | 0.761098 | 0.890232 | 0.635842 |
| | **`RevB_BioConsistentScoped_OrigCov_RewriteCredit`** | **`8,772` (`+250 / -13 = +237`)** | **812** | **`10,983` (`+298 / -10 = +288`)** | **10,572** | **0.816749** | **0.761042** | **0.890175** | **0.635829** |
| | `RevB_Strict_OrigCov_RewriteCredit` | `8,772` (`+250 / -13 = +237`) | 812 | `10,983` (`+298 / -10 = +288`) | 10,572 | 0.816749 | 0.761042 | 0.890175 | 0.635829 |
| **`trec-covid`** (`30`, `21`) | `L0_literal` | `181` (`+0 / -0 = +0`) | 0 | `1,144` (`+0 / -0 = +0`) | 0 | 1.000000 | 0.012308 | 0.075780 | 0.808651 |
| | `Original_Frozen_V1_BioConsistent` | `185` (`+6 / -2 = +4`) | 1 | `1,191` (`+89 / -42 = +47`) | 177 | 1.000000 | 0.012603 | 0.079892 | 0.808651 |
| | **`RevB_BioConsistentScoped_OrigCov_RewriteCredit`** | **`185` (`+6 / -2 = +4`)** | **1** | **`1,191` (`+89 / -42 = +47`)** | **177** | **1.000000** | **0.012603** | **0.079892** | **0.808651** |
| | `RevB_Strict_OrigCov_RewriteCredit` | `183` (`+4 / -2 = +2`) | 1 | `1,183` (`+76 / -37 = +39`) | 149 | 1.000000 | 0.012496 | 0.079068 | 0.808651 |
| **`scidocs`** (`618`, `539`) | `L0_literal` | `418` (`+0 / -0 = +0`) | 0 | `955` (`+0 / -0 = +0`) | 0 | 0.449838 | 0.137271 | 0.315156 | 0.251038 |
| | `Original_Frozen_V1_BioConsistent` | `419` (`+2 / -1 = +1`) | 34 | `968` (`+14 / -1 = +13`) | 634 | 0.451456 | 0.137594 | 0.319364 | 0.251218 |
| | **`RevB_BioConsistentScoped_OrigCov_RewriteCredit`** | **`419` (`+2 / -1 = +1`)** | **33** | **`967` (`+13 / -1 = +12`)** | **610** | **0.451456** | **0.137594** | **0.319040** | **0.251218** |
| | `RevB_Strict_OrigCov_RewriteCredit` | `419` (`+2 / -1 = +1`) | 33 | `967` (`+13 / -1 = +12`) | 610 | 0.451456 | 0.137594 | 0.319040 | 0.251218 |

### 4.3 Comparison of `StrictRevB` vs Corrected `BioConsistentScoped`

Per Item 4 (*"Compare Strict and corrected BioConsistent policies without treating the two additional TREC-COVID hits as sufficient justification for weaker protections"*):
1. **Why V1 `BioConsistent` had weaker protection than V1 `Strict`:** In V1, `BioConsistent` was genuinely weaker than `Strict` on non-biomedical queries because bare `"2"`, `"19"`, and `"2019"` in `NAMED_DISEASE_TOKENS` disabled verbatim protection for any query containing `"2"`, `"19"`, or `"2019"` (`bio_ce_01..05`).
2. **In `RevB`, `BioConsistentScoped` and `StrictRevB` have identical protection on all non-biomedical queries and all non-biomedical tokens:**
   - Because `mark_explicit_biomedical_spans` restricts `in_bio_span = true` exclusively to contiguous `["covid", "19"]`, `["sars", "cov", "2"]`, `["sars", "cov2"]`, `["2019", "ncov"]` and standalone `"covid" | "coronavirus" | "cov2" | "ncov"`, and `compute_doc_biomedical_mask` prevents document biomedical tokens from satisfying `non_bio_protected_tokens`, **`BioConsistentScoped` enforces the exact same verbatim + contiguous-compound requirements as `StrictRevB` on every non-biomedical token, number, year, version, and identifier** (`0 / 12` negative counterexamples admitted by both; `0 / 28` negative adversarial pulls by both; identical numbers on `arguana`, `quora`, and `scidocs`).
   - The **only** behavioral difference between `BioConsistentScoped` and `StrictRevB` is whether an explicit `"COVID-19"` span (`["covid", "19"]`) or `"SARS-CoV-2"` span (`["sars", "cov", "2"]`) in a biomedical query is allowed to match its audited lexical alias (`"SARS-CoV-2"` / `"coronavirus"` / `"COVID-19"`) in the candidate document (`+4` vs `+2` net `@10`, `+47` vs `+39` net `@100` on `trec-covid`).
   - Both `QPS_V2.01_plus_Frozen_A123_Guarded_M1_RevB` (`BioConsistentScoped`) and `QPS_V2.01_plus_Frozen_A123_Guarded_M1_RevB_Strict` (`StrictRevB`) are frozen in [FROZEN_CANDIDATE_REVB_MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_REVB_MANIFEST.json) so leadership can authorize either `BioConsistentScoped` (recommended, since its numeric/ID protection is now strictly isomorphic to `StrictRevB` outside explicit COVID-19/SARS-CoV-2 terminology spans) or `StrictRevB`.

### 4.4 36-Case Adversarial Suite & 13-Case Targeted Counterexample Summary

| Evaluation Suite / Slice | `L0_literal` | `Rust_A123_Unguarded` | Immutable V1 `BioConsistent` | `RevB_Bio_OrigCov_Blanket` | **`RevB_Bio_OrigCov_RewriteCredit`** | **`RevB_Strict_OrigCov_RewriteCredit`** |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| **36-Case Positive Recovery (`8` cases)** | `6 / 8` | `8 / 8` (`+2`) | `8 / 8` (`+2`) | `6 / 8` (`+0`, loses `06, 08`) | **`8 / 8` (`+2` retained)** | **`8 / 8` (`+2` retained)** |
| **36-Case Exact-ID & Prot No-Result New Pulls (`7` cases)** | `0` | `2 / 7` (`phx_dev_29, 31`) | `0 / 7` | `0 / 7` | **`0 / 7`** | **`0 / 7`** |
| **36-Case `reversed_roles` New Pulls (`4` cases, incl. `phx_dev_16`)** | `0` | `1 / 4` (`phx_dev_16`) | `1 / 4` (`phx_dev_16`) | `0 / 4` | **`0 / 4` (`phx_dev_16` blocked)** | **`0 / 4` (`phx_dev_16` blocked)** |
| **36-Case All Negative Categories New Pulls (`28` cases)** | `0` | `3 / 28` | `1 / 28` | `0 / 28` | **`0 / 28`** | **`0 / 28`** |
| **13-Case Targeted Counterexamples (`12` neg + `1` pos)** | — | `12 / 12` neg admitted | `12 / 12` neg admitted | `0 / 12` neg, `1 / 1` pos | **`0 / 12` neg, `1 / 1` pos (`13/13` PASS)** | **`0 / 12` neg (`0/1` bio alias pos)** |

### 4.5 True End-to-End Rust Latency (`rev_b_eval.exe --release`, `10,363` Queries)

From [rev_b_dev_comparison.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/rev_b_dev_comparison.json#L701-L848):

| Pipeline / Scope | Queries | Median (`us`) | p95 (`us`) | p99 (`us`) | Mean (`us`) |
| --- | ---: | ---: | ---: | ---: | ---: |
| `L0_literal` (Incumbent) | 10,363 | **13,693.5** (`13.69 ms`) | **26,664.2** (`26.66 ms`) | **32,410.6** (`32.41 ms`) | 13,943.8 |
| `Original_Frozen_V1_BioConsistent` (Amortized Total) | 10,363 | **14,467.4** (`14.47 ms`, `+0.77 ms`) | **28,284.7** (`28.28 ms`, `+1.62 ms`) | **36,393.7** (`36.39 ms`, `+3.98 ms`) | 14,867.6 |
| **`RevB_BioConsistentScoped_OrigCov_RewriteCredit` (Amortized Total)** | **10,363** | **14,372.5** (`14.37 ms`, `+0.68 ms`) | **28,134.1** (`28.13 ms`, `+1.47 ms`) | **36,019.1** (`36.02 ms`, `+3.61 ms`) | **14,970.9** |
| **`RevB_Strict_OrigCov_RewriteCredit` (Amortized Total)** | **10,363** | **14,341.6** (`14.34 ms`, `+0.65 ms`) | **28,110.9** (`28.11 ms`, `+1.45 ms`) | **35,964.7** (`35.96 ms`, `+3.55 ms`) | **14,945.1** |
| `RevB` Triggered-Only Total | 5,182 | **15,070.0** (`15.07 ms`) | **29,344.5** (`29.34 ms`) | **40,299.6** (`40.30 ms`) | 15,941.6 |
| — `RevB` Triggered Stage 1: Gen + Protection Profile | 5,182 | **79.2** | **153.7** | **230.0** | 87.2 |
| — `RevB` Triggered Stage 2: Conditional Alt Search (`<= 2`) | 5,182 | **617.3** | **3,286.6** | **18,901.7** | 1,323.4 |
| — `RevB` Triggered Stage 3: `ProtGuard` + `OrigCov` + `M1` Merge | 5,182 | **303.7** | **3,978.0** | **5,138.6** | 643.4 |

---

## 5. Qualification Recommendation & New Artifact Hashes

### Determination: **`B` — A revised, separately frozen candidate (`QPS_V2.01_plus_Frozen_A123_Guarded_M1_RevB`) is preferable.**

1. **Why `A` (original V1 freeze) is rejected:** The second scientist's audit identified real, reproducible safety flaws in V1: unscoped `NAMED_DISEASE_TOKENS` (`2`, `19`, `2019`) weakened numeric/version/year/ID protection (`12 / 12` negative counterexamples admitted by V1), unprotected kebab-case/CLI/dotted compounds left `phoenix-lexical-qps` exposed, and shortened queries could bypass QPS's `coverage_floor = 0.20` (`phx_dev_16`).
2. **Why `B` (`RevB` separate freeze) is preferable over `C`:** Every structural safety failure identified in Items 1 and 2 is deterministically closed in Rust ([src/rev_b_safety.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs), `13 / 13` counterexamples passed, `0 / 28` negative adversarial pulls, `8 / 8` positive adversarial recoveries), while the `DEVELOPMENT` retrieval improvement survives completely intact (**`+242` net relevant `@10` (`+258 / -16`), `846` `qnp@10`, `+347` net `@100`, `+0.68 ms` median end-to-end latency overhead**; or **`+240` net `@10`, `+339` net `@100`** under `RevB-Strict`). The pooled `30.522` trigger portability limitation is fully characterized across corpora and query lengths without retuning.

### Key Artifact SHA-256 Hashes ([FROZEN_CANDIDATE_REVB_MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_REVB_MANIFEST.json))

- `experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_MANIFEST.json` *(Immutable V1)*: `317c25501bd65652e30d808bd12f2fa3e66f86297a16891c1927e07845c21bdf`
- `experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_DEV_REPORT.md` *(Immutable V1)*: `95056197faeacb0e3b45fefccf5a942bf3fca7f5fe3fb7e1a2d8823128f649c1`
- `experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/lib.rs` *(Immutable V1)*: `e99b9dbb60df89ef3736f307c6713a77d2c9b540b81b27347f7de942d80f7653`
- `experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/bin/frozen_candidate_eval.rs` *(Immutable V1)*: `f9c4f2027d4ff6bb156a228765f127718064973606c9b2dc0527902c0afecc74`
- `experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs` *(New `RevB`)*: `a91974fc0d2db4c4417f43d8d63b1932163388312755ddddc93354addf7bcc4e`
- `experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/bin/rev_b_eval.rs` *(New `RevB`)*: `c42edf7a004e27a63e28032d91dc160295d23ca74acb4a3ee0e922530cf3d867`
- `experiments/phoenix-contextual-retrieval-02/results/rev_b_dev_comparison.json` *(New `RevB`)*: `05a19e3a6f7a5118d70525fb660958993febd836b12c9d22d414b6c3f4a4637d`
- `experiments/phoenix-contextual-retrieval-02/cache/corpus_lexicon.json` *(Immutable)*: `fbc5250ea8a9051ed816731f456842dc46eac08712cfc6e453f1dcc3334de9cc`

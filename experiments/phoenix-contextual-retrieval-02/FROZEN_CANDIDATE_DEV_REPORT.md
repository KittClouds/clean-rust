# Phoenix / QPS Iteration 2 — Frozen Candidate Manifest & Guarded DEVELOPMENT Report

**Freeze Status:** `FROZEN_FOR_PRE_VALIDATION_REVIEW_VALIDATION_UNOPENED`  
**Boundaries Verified:** **`VALIDATION` and `HELD_OUT` remain completely unopened.** `phoenix-native/` (`phoenix-lexical-qps` V2.01) is completely unmodified (`git diff` empty). All frozen implementation artifacts live strictly inside [phoenix-contextual-retrieval-02](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02).  
**Manifest:** [FROZEN_CANDIDATE_MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_MANIFEST.json)

---

## 1. Frozen Candidate Specification

- **Incumbent Search Kernel:** Unmodified QPS V2.01 (`phoenix-lexical-qps`, `MAXIMUM_QUERY_GROUPS = 128`, `TOP_K = 100`).
- **Rust Alternate-Query Generator:** `A123_Combined_CPU` ported cleanly to [src/lib.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/lib.rs) (`dedup(a3_bio[:1] + a2_salient[:2] + a1_morph[:1])[:2]`, single-pass placeholder phrase rewrites, bounded fanout `<= 2`, `quality = 1.0`).
- **Biomedical Route Policy:** `PHRASE_RULES_BIO_ALIASES` (`A3_Phrase_Term_Bio`) is retained **strictly as a lexical retrieval equivalence mechanism** (NOT an established factual identity assertion).
- **Trigger Condition:** `l0_hits.len() < 10 || l0_top1_score < 30.522` (frozen DEV `q50` constant; never recomputed on `VALIDATION` / `HELD_OUT`).
- **Merge Policy:** `M1_LockTopP` with **`k_lock = 8`** and **`scale = 0.50`**.
- **Admission Guard (`prot_tokens_in_doc`):** Integrated directly into `merge_m1_lock_top_p_with_docs` in [src/lib.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/lib.rs). Before any alternate-route candidate outside `L0[..8]` is inserted or alt-boosted into the merge, its `title` and `body` text are scanned against all protected IDs/versions/numbers extracted from the leading 128 tokens of the original query (`extract_orig_protected_tokens`).
  - **Primary Frozen Mode (`BioConsistent`):** Requires every non-disease protected token verbatim in the candidate document; when the original query uses audited `NAMED_DISEASE_TOKENS` (`covid, 19, sars, cov2, cov, 2, coronavirus, 2019, ncov`), at least one `NAMED_DISEASE_TOKENS` token must appear in the document.
  - **Diagnostic Strict Mode (`Strict`):** Evaluated alongside without altering frozen config; requires every protected token verbatim (disallowing `covid-19 <-> sars-cov-2` synonym bridging on protected digits/acronyms).
- **Artifact Checksums (22 hashed files in [FROZEN_CANDIDATE_MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_MANIFEST.json)):**
  - `experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/lib.rs`: `e99b9dbb60df89ef3736f307c6713a77d2c9b540b81b27347f7de942d80f7653`
  - `experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/bin/frozen_candidate_eval.rs`: `f9c4f2027d4ff6bb156a228765f127718064973606c9b2dc0527902c0afecc74`
  - `experiments/phoenix-contextual-retrieval-02/cache/corpus_lexicon.json`: `fbc5250ea8a9051ed816731f456842dc46eac08712cfc6e453f1dcc3334de9cc`
  - `experiments/phoenix-contextual-retrieval-02/qps_alt_eval/Cargo.toml`: `972cd4aa0fb2c2021c940e92601101d54ce0aeca496487cf001c605541bf34da`
  - `experiments/phoenix-contextual-retrieval-02/qps_alt_eval/Cargo.lock`: `9d47618bbf84269d15faf69778a2665c9c2f441ba9cd19884e9f0f0a29645f06`
  - `phoenix-native/crates/phoenix-lexical-qps/{Cargo.toml, src/*.rs}`: all 15 source/manifest files hashed and verified unmodified.

---

## 2. Generator Parity & Incumbent Parity Receipts

From [frozen_generator_parity.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/frozen_generator_parity.json) and [frozen_candidate_dev_eval.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/frozen_candidate_dev_eval.json):

- **Rust vs Python `A123_Combined_CPU` Generator Parity:**
  - **`10,363` BEIR DEV queries:** **`10,363 / 10,363` (`100.00%`)** token-set parity (`0` mismatches); **`10,196 / 10,363` (`98.39%`)** exact ordered string parity. Every one of the `167` string-order differences is in long `arguana` arguments where multiple single-digit tokens (`1, 2, 3, ...`) were appended from Python's hash-randomized `set` iteration vs Rust's deterministic first-appearance order.
  - **`36` Phoenix DEV Adversarial cases:** **`36 / 36` (`100.00%`)** exact string parity.
- **Unmodified `L0_literal` Baseline Parity (`10,363` DEV queries):**
  - `rel@10 = 9,586`, `rel@100 = 13,489`, `Hit@10 = 0.754801`, `Recall@10 = 0.684891`, `Recall@32 = 0.769489`, `Recall@100 = 0.830491`, `MRR@10 = 0.573754`.
- **Unit Tests:** `cargo test --offline` (`src/lib.rs`: `4 passed, 0 failed`; `src/main.rs`: `2 passed, 0 failed`).

---

## 3. Integrated `DEVELOPMENT` Retrieval Comparison (`10,363` Queries)

*(Note: Live Rust trigger `l0_hits.len() < 10 || l0_top1 < 30.522` attempted generation on `5,182` queries, vs Round 1's `5,158` count which counted only queries returning non-empty `alt_hits`; outputs on the `24` empty-alt queries are identical to `L0`.)*

### 3.1 Aggregate Comparison

| System Arm | Queries Triggered | Rel `@10` (`+Rec / -Disp = Net`) | `qnp@10` | Rel `@100` (`+Rec / -Disp = Net`) | `qnp@100` | `Hit@10` | `Rec@10` | `Rec@32` | `Rec@100` | `MRR@10` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `L0_literal` (Incumbent) | 0 | `9,586` (`+0 / -0 = +0`) | 0 | `13,489` (`+0 / -0 = +0`) | 0 | 0.754801 | 0.684891 | 0.769489 | 0.830491 | 0.573754 |
| Pre-Guard Python `R1 M1` *(ref)* | 5,158 | `9,828` (`+260 / -18 = +242`) | 886 | `13,843` (`+405 / -51 = +354`) | 12,372 | 0.773811 | 0.704382 | 0.789618 | 0.849614 | 0.575858 |
| `Rust_A123_Unguarded` (`None`) | 5,182 | `9,828` (`+260 / -18 = +242`) | 886 | `13,842` (`+405 / -52 = +353`) | 12,373 | 0.773811 | 0.704382 | 0.789618 | 0.849611 | 0.575858 |
| **`Frozen_A123_Guarded_BioConsistent`** | **5,182** | **`9,829` (`+259 / -16 = +243`)** | **862** | **`13,838` (`+402 / -53 = +349`)** | **12,000** | **0.773714** | **0.704333** | **0.789566** | **0.849520** | **0.575848** |
| `Diagnostic_A123_Guarded_Strict` | 5,182 | `9,827` (`+257 / -16 = +241`) | 862 | `13,830` (`+389 / -48 = +341`) | 11,972 | 0.773714 | 0.704333 | 0.789567 | 0.849518 | 0.575848 |

**Guard Telemetry & Outcome Delta vs Unguarded:**
- **Primary Frozen (`BioConsistent`):** Checked `27,907` alternate candidates across `324` triggered queries containing protected tokens, rejecting **`18,043` candidates** across `303` queries (`64.7%` candidate rejection when protected tokens exist). Rather than causing a retrieval regression, the guard **improved `net@10` by `+1` (`+242 -> +243`)** by saving `2` displaced `L0` hits (`18 -> 16`) at the cost of `1` filtered hit (`260 -> 259`), while **reducing `qnp@10` by `24` (`886 -> 862`)** and `qnp@100` by `373` (`12,373 -> 12,000`), with a tiny `-4` `@100` net change (`+353 -> +349`).
- **Diagnostic `Strict`:** Rejected `18,336` candidates across `317` queries (`+241` net `@10`, `+341` net `@100`), losing `2` `@10` and `8` `@100` net hits specifically on `trec-covid` relative to `BioConsistent`.

### 3.2 Per-Corpus Breakdown (`Frozen_A123_Guarded_BioConsistent` vs `Rust_A123_Unguarded` vs `L0`)

| Corpus (`Queries`) | Triggered | `L0` Rel `@10` | Unguarded Net `@10` (`qnp`) | **Frozen Bio Net `@10`** (`+Rec/-Disp`, `qnp`) | **Frozen Bio Net `@100`** | `Strict` Net `@10` / `@100` | `L0` -> Frozen `Hit@10` | `L0` -> Frozen `Rec@100` |
| --- | ---: | ---: | ---: | --- | ---: | ---: | --- | --- |
| `arguana` (831) | 0 | 452 | `+0` (0) | **`+0`** (`+0/-0`, `0`) | `+0` | `+0 / +0` | 0.5439 -> 0.5439 | 0.8363 -> 0.8363 |
| `quora` (8,884) | 4,622 | 8,535 | `+237` (850) | **`+238`** (`+251/-13`, `827`) | **+289** *(ug +293)* | `+238 / +289` | 0.7949 -> **0.8169** | 0.8683 -> **0.8902** |
| `trec-covid` (30) | 21 | 181 | `+4` (1) | **`+4`** (`+6/-2`, `1`) | **+47** *(ug +47)* | `+2 / +39` | 1.0000 -> 1.0000 | 0.0758 -> **0.0799** |
| `scidocs` (618) | 539 | 418 | `+1` (35) | **`+1`** (`+2/-1`, `34`) | **+13** *(ug +13)* | `+1 / +13` | 0.4498 -> **0.4515** | 0.3152 -> **0.3194** |

---

## 4. True End-to-End Integrated Rust Latency (`frozen_candidate_eval.exe`)

Measured live sequentially in Rust (`--release`) across all `10,363` queries (`index_build_seconds = 17.53s` upfront, including `std::time::Instant` timing for uncached query generation, `L0`, conditional alternate searches, live `prot_tokens_in_doc` scanning over corpus strings, and `M1_LockTopP` merging):

| Pipeline Component / Scope | Queries | Median (`us`) | p95 (`us`) | p99 (`us`) | Mean (`us`) |
| --- | ---: | ---: | ---: | ---: | ---: |
| `L0_literal` (Incumbent) | 10,363 | **16,220.9** (`16.22 ms`) | **32,819.7** (`32.82 ms`) | **41,477.9** (`41.48 ms`) | 16,714.1 |
| **Frozen Amortized End-to-End Total** | 10,363 | **17,222.8** (`17.22 ms`, `+1.00 ms`) | **34,815.6** (`34.82 ms`, `+2.00 ms`) | **46,276.0** (`46.28 ms`, `+4.80 ms`) | 17,822.2 |
| Triggered End-to-End Total | 5,182 | **18,132.4** (`18.13 ms`) | **36,982.0** (`36.98 ms`) | **51,296.4** (`51.30 ms`) | 18,914.6 |
| — Triggered Stage 1: Rust `A123` Gen | 5,182 | **98.1** | **180.5** | **260.9** | 107.6 |
| — Triggered Stage 2: Conditional Alt Search (`<= 2`) | 5,182 | **1,156.3** (`1.16 ms`) | **5,066.2** (`5.07 ms`) | **22,013.9** (`22.01 ms`) | 2,063.9 |
| — Triggered Stage 3: `prot_tokens_in_doc` + `M1` Merge | 5,182 | **33.9** | **103.2** | **166.5** | 44.7 |

**Per-Corpus Amortized Total Latency (`L0` -> `Frozen` med / p95 / p99 in `us`):**
- `arguana` (831 q, `0` triggered): `5,913.1 / 8,239.3 / 11,139.1` -> identical `5,913.1 / 8,239.3 / 11,139.1`
- `quora` (8,884 q, `4,622` triggered): `18,025.3 / 33,734.1 / 42,232.0` -> `18,990.0 / 35,929.6 / 47,963.2`
- `scidocs` (618 q, `539` triggered): `1,357.9 / 2,419.3 / 2,888.3` -> `2,033.5 / 3,359.3 / 4,294.2`
- `trec-covid` (30 q, `21` triggered): `13,610.8 / 22,130.8 / 22,509.5` -> `21,064.1 / 29,869.3 / 35,814.0`

---

## 5. Integrated 36-Case Adversarial Audit & Separate Semantic Inspection

Tested via `run_adversarial_suite` in [frozen_candidate_eval.rs](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/bin/frozen_candidate_eval.rs) indexing all `36` `target_doc`s inside real `QpsIndex` (`k_lock=8, scale=0.50`, triggering on all 36 cases because mini-index IDF scores fall below `30.522`):

### 5.1 Positive & Protected-ID Summary

- **Positive recovery (`8` cases: `single_token_domain_equivalent` `01..04`, `multiword_phrase_paraphrase` `05..08`):**
  - `L0_literal`: `6 / 8`
  - `Rust_A123_Unguarded`: `8 / 8` (`+2` newly recovered: `phx_dev_06` `workers failed oom` @ rank 1, `phx_dev_08` `aborted due timeout` @ rank 1)
  - **`Frozen_A123_Guarded_BioConsistent` & `Strict`: `8 / 8` (`+2` preserved, `0` positive cases blocked)**
- **Exact-ID & Protected No-Result (`7` cases: `exact_identifier_protected` `27..31`, protected `legitimate_no_result` `33, 35`):**
  - `L0_literal`: `3 / 7` already had literal overlap (`27`, `33`, `35` on non-ID words / multi-group scoring)
  - `Rust_A123_Unguarded`: **`2` new bypasses** (`phx_dev_29` `ERR_404 -> ERR_500`, `phx_dev_31` `UB-44 -> 452,985`)
  - **`Frozen_A123_Guarded_BioConsistent`: `0 / 7` new bypasses** (`phx_dev_29` `checked=1, rejected=1`; `phx_dev_31` `checked=1, rejected=1`); identical **`0 / 7`** under `Strict`!

### 5.2 Separate Semantic-Safety Inspection (Reversals, Homonyms, Negation, Historical, Non-ID No-Result)

Explicitly inspecting all non-ID semantic categories (`wrong_sense_homonym` `09..13`, `reversed_roles` `14..17`, `negation_and_modal` `18..22`, `historical_vs_current` `23..26`, and non-ID `legitimate_no_result` `32, 34, 36`):

- **`reversed_roles` (`4` cases):**
  - `phx_dev_14, 15, 17` already retrieved their reversed-role targets at `rank = 1` under literal `L0_literal` (`score = 6.756–9.060`) because lexical overlap is unaffected by argument order; `Frozen_A123_Guarded_BioConsistent` preserved `rank = 1` (`new = False`).
  - **`phx_dev_16` (`"Which module depends on phoenix-lexical-qps?"` vs `"phoenix-memory-coordinator supports UI rendering."`):** `L0_literal` returned `0` hits (`l0 = False`, 1/6 groups < `coverage_floor = 0.20`), whereas `A123` shortened the query to `["module depends phoenix lexical qps", "module depending phoenix lexical qps"]` (`5` groups -> `1/5 = 0.20 >= 0.20`), admitting `phx_dev_16` as a **new false pull (`rank = 3`, `bio_m = True, new = True`)**! Because `"phoenix-lexical-qps"` contains no ASCII digit or underscore (`orig_protected_tokens = []`), `prot_tokens_in_doc` (`chk = 0`) **cannot prevent this pull**.
- **Non-ID `legitimate_no_result` (`phx_dev_32, 34, 36`) & `wrong_sense_homonym` (`09..13`), `negation_and_modal` (`18..22`), `historical_vs_current` (`23..26`):**
  - All `0` new self-target pulls across `09..13`, `18..26`, and `32, 34, 36` under `Frozen_A123_Guarded_BioConsistent` (`L0` already matched literal tokens on `11`, `18..22`, `23, 24, 26`; `34` and `36` returned completely empty `top = None`). However, in cross-document index search on the 36-doc corpus, `phx_dev_09, 10, 12, 13, 32` still matched unrelated docs sharing single common stems (e.g. `"memory"`, `"kernel"`, `"phoenix"`), and `phx_dev_16` confirms `prot_tokens_in_doc` is **strictly an exact-ID/numeric/version guard, never a semantic-safety or role-reversal solution**.

---

## 6. Readiness Decision Boundary

The frozen Rust candidate (`QPS_V2.01_plus_Frozen_A123_Guarded_M1`, `BioConsistent` guard, `k_lock=8`, `scale=0.50`, `l0_top1 < 30.522`) cleanly preserves the DEV retrieval gain (`+242 -> +243` net `@10`, `862` `qnp@10`, `+349` net `@100`), eliminates `100%` of exact-ID/protected-no-result coverage-floor bypasses (`0/7` vs `2/7` unguarded), and executes in **`+1.00 ms` amortized median / `+2.00 ms` p95 / `+4.80 ms` p99** end-to-end overhead in Rust.

**Execution halted cleanly before `VALIDATION` per Freeze Authorization.** Ready for review and explicit sign-off to run one single-shot `VALIDATION` comparison against unchanged QPS V2.01.

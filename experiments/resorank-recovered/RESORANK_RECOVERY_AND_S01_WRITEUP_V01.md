# resorank: recovery, tests, S01 benchmark and module guide (V01)

**Status:** recovery complete; unit tests pass; S01 benchmark complete for 8 of 9 arms; one upstream panic recorded as an outcome. Proposed engineering evidence on previously exposed developmental material. AI-only, single operator, not independently reviewed. No production change, no Gate 4 access.

## 1. Provenance

- **Source:** `KittClouds/crepe-notes`, branch `Machine-webapp-exp`, commit `c0b59139e543b99d8a2653d000a74a256a5a05f8`, path `src/rust/kittcore/src/resorank/`.
- **Recovered:** 8 files in `src/resorank/`. Each git blob hash equals the upstream tree entry (8 of 8). Recovery used `git show` with autocrlf disabled. A plain checkout on Windows converts line endings to CRLF, which changes every blob hash.
- **Other copy:** the same repo also has `src-tauri/src/resorank/` (no `incremental.rs`). It is a different revision. The branch's own recorded test run (`src-tauri/resorank_test.txt`, 31 tests) was on that copy; this recovery uses the `kittcore` copy named in the request.
- **Clean-rust history:** `git log` shows resorank commits in `clean-rust` (`048a58a2` and later). They are not used here.

## 2. Unit tests

`cargo test --release`: **28 passed, 0 failed** on the verbatim sources.

- **Upstream defect:** `entropy.rs` and `scorer.rs` `#[cfg(test)]` modules import `crate::types::FieldOccurrence`, which kittcore does not define at its root. As shipped, `kittcore`'s own test build fails at those two imports.
- **Harness fix:** `src/lib.rs` adds a `pub mod types { pub use crate::resorank::types::*; }` alias. The resorank files are not edited.
- **Not exercised:** the `#[wasm_bindgen]` entry points compile natively because `wasm-bindgen` and `serde-wasm-bindgen` build on the host. Their JavaScript-facing behaviour was not tested.

## 3. What resorank is

ResoRank is a BM25F-style lexical scorer with three optional extensions: a segment-proximity multiplier, an exact-phrase boost, and BM𝒳 (entropy and adaptive-alpha) weighting. It indexes per-term, per-field occurrence data and a 16-bit segment mask per term per document.

### 3.1 Data model (`types.rs`, `config.rs`)

- `TokenMetadata` is one term in one document: per-field `tf` and `field_length`, a `segment_mask` (bit *s* set when the term occurs in segment *s*), and `corpus_doc_frequency`.
- `DocumentMetadata` holds field lengths and total token count.
- `ResoRankConfig` defaults: `k1` 1.2; title field weight 2.0 and body 1.0, both with `b` 0.75; `proximity_alpha` 0.5; `max_segments` 16; phrase boost ×1.5; BM𝒳 off.
- Presets: `production` (= default), `latency` (no phrase boost, no BM𝒳), `bmx_entropy_only`, `bmx` (full BM𝒳).
- `CorpusStatistics` carries `total_documents`, average field lengths and average document length.

### 3.2 Term weight (`math.rs`)

- **Length-normalised TF:** `tf / (1 − b + b·fieldLen/avgFieldLen)`. The BM𝒳 variant adds `γ·ℰ` to the denominator, where ℰ is the normalised average query-term entropy.
- **Field aggregation:** each term's contribution is the sum over fields of `weight_f · normTF_f`.
- **Saturation:** `saturate_bmx(S, k1)`. Under `use_adaptive_alpha` it uses α from `calculate_adaptive_alpha(avgDocLen)` instead of `k1`.
- **IDF:** `ln(1 + (N − df + 0.5)/(df + 0.5))`, with the usual zero guard.
- **Term score:** `IDF · saturate(aggregated)`.

### 3.3 Proximity (`proximity.rs`) — four strategies, one selected per scorer

- **Global / IdfWeighted:** the common-segment count of all query terms, `popcount(AND of masks) / min(#terms, 16)`, times `1 + avgIDF/idfScale`, times a length decay `exp(−λ · docLen/avgDocLen)`. Multiplier `1 + α · that`.
- **PerTerm:** for each term, its average pairwise segment overlap with *earlier* terms, normalised by 16. Multiplier `1 + α · that`, applied per term. **This is the strategy that panics (§5).**
- **Pairwise:** the same average over all term pairs.
- **Phrase:** `detect_phrase_match` checks adjacent positions; a match multiplies the score by `phrase_boost_multiplier`.

### 3.4 Scoring path (`scorer.rs`)

- `index_document` stores per-document metadata and the per-term token map. Token segment masks can be remapped for adaptive segment counts.
- `search(query, k)` builds the candidate set from the query terms' posting lists, scores each candidate, sorts by score, and truncates. A candidate needs score > 0.
- **Single-term queries** use `score_single_term`. It skips the multi-term proximity and phrase logic, and under BM𝒳 it fixes avg-entropy to 1.0.
- **Multi-term queries** go through `explain_score`: each term's BM25F contribution is accumulated, the per-term proximity (if selected) is applied as the terms are added, then the global proximity multiplier and phrase boost are applied.
- `explain_score` also returns per-term breakdowns, field contributions and masks. Those drive the explanation output.

### 3.5 BM𝒳 entropy (`entropy.rs`)

- `EntropyCache` is an LRU cache of raw entropy per term, keyed by the term's postings (capacity 1000 by default).
- `calculate_query_entropy_stats` normalises each query term's entropy by the query maximum and takes the mean as ℰ.
- BM𝒳 similarity adds `β` to single-term scores; `calculate_beta(N)` supplies `β`.

### 3.6 Incremental scorer (`incremental.rs`)

- `ResoRankIncrementalScorer` accumulates per-document state as terms stream in (`nextTerm`, `addFieldContribution`, `finalizeTerm`, `getScores`), for streaming tokenisation.
- It has its own explanation type, `IncrementalScoreExplanation`.
- It is not used by the benchmark; its three tests pass.

### 3.7 Capacity helpers (`config.rs`)

- `CorpusSize`, `estimate_capacity`: throughput and latency estimates by corpus size. These are estimates, not measurements. They are not used in this report.

## 4. S01 benchmark

**Instrument:** the frozen NEON S01 corpus (150 docs), queries (40, seven strata) and qrels (6,000 judgments). The same material was used for the GEN flights, so the comparison is on previously exposed developmental data.

**Mapping choices** (fixed in the lock, `results/RESORANK_S01_BENCH_LOCK_V01.json`):
- Fields: title (weight 2.0) and body (weight 1.0), the upstream defaults.
- Tokeniser: lowercase alphanumeric plus `_`, aligned with the QPS tokeniser.
- Segments: sentence punctuation (`. ! ? \n \r`) increments a segment, folded into 16 mask bits.
- Query terms: unique lowercase tokens of the query text.
- Delivery: fixed top 24 under a 32 KiB byte budget (same rule as the GEN flights).

**Metrics:** Recall@10 macro and nDCG@10 macro, using the GEN flight definitions. Also: returned top-10 slots, relevant precision, grade-0 count, `unrelated` relation-tag count (not the same as all non-relevant results), identifier collisions (rank-1 grade-0 on identifier and high-overlap strata), fixed-delivery precision, a determinism probe, and 11 warm sweeps for latency.

### 4.1 Results

| Arm | R@10 | nDCG@10 | Relevant precision | Grade-0 in top 10 | Unrelated tag (share) | Identifier collisions | Delivered relevant / items | p50 µs | p95 µs |
|---|---:|---:|---:|---:|---:|---:|---|---:|---:|
| **resorank production (default)** | 0.727 | 0.765 | 0.255 | 298 | 268 (0.670) | 5 | 137 / 956 (0.143) | 164 | 296 |
| resorank latency preset | 0.727 | 0.765 | 0.255 | 298 | 268 | 5 | 137 / 956 | 171 | 307 |
| resorank BMX entropy-only | 0.704 | 0.762 | 0.255 | 298 | 269 | 5 | 138 / 956 | 1017 | 1807 |
| resorank BMX full | 0.704 | 0.763 | 0.255 | 298 | 269 | 5 | 138 / 956 | 1057 | 1870 |
| ablation: proximity α = 0 | 0.729 | 0.769 | 0.260 | 296 | 267 | 5 | 138 / 956 | 169 | 328 |
| ablation: phrase boost off | 0.727 | 0.765 | 0.255 | 298 | 268 | 5 | 137 / 956 | 168 | 315 |
| ablation: proximity Global | 0.729 | 0.766 | 0.258 | 297 | 267 | 5 | 137 / 956 | 165 | 298 |
| ablation: proximity Pairwise | 0.732 | 0.770 | 0.260 | 296 | 267 | 5 | 138 / 956 | 162 | 278 |
| ablation: proximity PerTerm | — | — | — | — | — | — | — | — | — |

**PerTerm:** the arm panicked on its first affected query and has no metrics (§5). Its row is intentionally empty.

**Recorded GEN-flight references** (read from `GEN_ACQ_V02_GATE_RESULTS_V01.json`, not re-run): FTS5 0.740 / 0.797 with 259 unrelated; GEN frozen 0.594 / 0.694; GEN-ACQ v02 0.705 / 0.808 with 272 unrelated.

**Per stratum** (resorank production, recall / nDCG): identifier cross-notation 0.83 / 0.76; high-overlap distractor 0.80 / 0.68; reversed role 0.65 / 0.82; polarity 0.72 / 0.86; low-overlap 0.70 / 0.76; ordinary lexical 0.72 / 0.65; complementary 0.65 / 0.80.

### 4.2 Reading the table

- **Recall is high, precision is not.** Production reaches R@10 0.727: below FTS5 (0.740) and above GEN-ACQ v02 (0.705). Its nDCG (0.765) is below v02 (0.808) and FTS5 (0.797). Relevant precision (0.255) sits between FTS5 (0.275) and v02 (0.248).
- **Proximity barely matters on this instrument.** Removing it (α = 0) gives slightly higher metrics (R 0.729, nDCG 0.769). Pairwise and Global are within about 0.005. Phrase boost off changes nothing measurable.
- **BM𝒳 costs recall and latency.** Both BM𝒳 presets lose about 0.023 recall against default (0.704 vs 0.727), and run about six times slower at p95.
- **Latency is not comparable to the GEN flights.** resorank's `search` builds a candidate set and sorts per call, with heap allocation. The GEN harness uses a warm, pre-allocated workspace. The p95 figures here are a different measurement, so the numbers above are not a like-for-like speed comparison.
- **Ranking is not fully deterministic.** Repeat calls changed the order of tied candidates on 3–7 of 40 queries per arm. `search` collects candidates into a `HashSet` and sorts stably, so equal scores can come back in any order. A deterministic tie-break is needed before any result is reproducible to the document.
- **Fixed delivery drops 4 items** of the 960 possible (956 delivered) because of the byte budget on long documents. This is the same behaviour as the GEN references.

## 5. The PerTerm panic

- **Observed:** `range end index 4 out of range for slice of length 1` at `src/resorank/scorer.rs:312`, during the PerTerm arm.
- **Cause (from the code):** `explain_score` applies the per-term proximity using `accumulator.term_masks[..i]`, where `i` is the query-term index. `term_masks` is only appended in `score_term_bm25f` (`scorer.rs:397`), and that function returns early, before the push, for any term absent from the document. So after a missing earlier term, `term_masks` is shorter than `i`.
- **Scope:** any multi-term query where a term that is not in the document precedes a term that is. With unique query terms this is common on S01.
- **Not fixed here.** The code is kept verbatim. The arm is recorded as an upstream outcome. A minimal reproducer and the upstream fix (index `term_masks` by query position, pushing a zero mask for absent terms) are follow-up work.

## 6. Limits of this report

- The benchmark is written for this recovery. The upstream branch contains no resorank retrieval benchmark.
- Field and segment mapping are my choices, fixed before measurement. Other mappings could change the numbers.
- The S01 instrument was built for GEN flights. It is exposed developmental data, so these results are not held-out evidence.
- The panic-capture change was made before any measurement, after the first aborted attempt (lock `6a506bc2`). The re-recorded lock (`792e8b6c`) documents the amendment. Metrics, arms and parameters are unchanged.
- Latency measurements are not like-for-like with the GEN flights (§4.2).

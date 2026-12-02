# GEN Engineering Flight 04 · GEN-V3-ENTROPY-00 — ENTROPIC ASCENT

**Nature:** developmental capability discovery on previously exposed instruments (NEON S01; GEN-04 Dev V02; GEN-00 G-E and unobservable). Proposed, AI-only, single-operator evidence; not independently reviewed. Gate 4 not touched. No production change.

**Records:**
- Lock: [`results/GEN_V3_ENTROPY_LOCK_V01.json`](results/GEN_V3_ENTROPY_LOCK_V01.json), with one recorded harness amendment (§8).
- Frozen μ: [`results/GEN_V3_ENTROPY_MU_V01.json`](results/GEN_V3_ENTROPY_MU_V01.json).
- Full results: [`results/GEN_V3_ENTROPY_RESULTS_V01.json`](results/GEN_V3_ENTROPY_RESULTS_V01.json).
- Readable tables: [`results/GEN_V3_ENTROPY_SUMMARY_V01.md`](results/GEN_V3_ENTROPY_SUMMARY_V01.md).

## Answers to the flight's questions

| Question | Answer on this evidence |
|---|---|
| Does PCI contribute information beyond IDF? | **Barely, and not in the intended direction.** On S01 normalized PCI is tiny (median J̃ 0.018, max 0.122, so h ≤ 1.12). It correlates *positively* with df and negatively with IDF (Spearman ±0.50): concentration is slightly higher for common terms. |
| Is any benefit concentrated in particular strata? | No measurable benefit. E1 changes no ranking metric. E2 changes nDCG@10 by +0.0001 overall: one query up (Q16 +0.0085), one down (Q23 −0.0038). |
| Does correcting document length matter? | It changes *which* terms look concentrated (raw vs rate Spearman 0.32), but not the magnitude (mean absolute difference 0.015). For 64.5% of multi-document terms every posting has tf = 1. Their raw PCI is exactly 0, so their rate-PCI measures only how unequal the lengths of their documents are. |
| Coverage weighting or lexical scoring? | Lexical (E2) moves more than coverage (E1): 17 changed queries and 5 structural-pool swaps, against 2 within-top-10 reorders. Neither moves an aggregate metric. |
| Does additive coverage help independently of entropy? | **Scale decides.** Full strength (E3a, ~20% of the score) loses recall (0.713 → 0.708). Mean-matched strength (E3b, ~5%) gains a little: recall 0.721, nDCG 0.811, unrelated 269 against E0's 272. |
| Does historical entropy modulation beat its scale-matched control? | **No.** E4 and E3b have identical aggregates (0.721 / 0.811 / 269 unrelated) and change the same 18 queries. Their nDCG deltas match on 39 of 40 queries (Q16 differs), and their top-10 membership differs on one (Q26). See the [reconciliation addendum](ARMORFORGE_GEN_V3_ENTROPY_ADDENDUM_V01.md). E4's per-query coefficient does vary (0.48× to 1.92× of m·μ), but the additive term is too small relative to structural scores for that variation to reorder anything. |
| Identifier integrity and complementary evidence? | Preserved by every arm: V02 936/1,200, G-E 135/144, multi-witness 144/144, role-swap 48/48 with 48/48 positive margins. Zero regressions against E0 on all historical sets. Rank-1 identifier collisions stay at 1. |
| What does it cost? | Statistics build in about 1.1 ms for 150 documents. Query-time state is 39 KB (+7.6% index), with 98 KB of descriptive arrays. Mean acquire/score time rises by 0.9–3.1 µs (+4–13%). Delivery allocations stay at 0 and warm scratch stays stable. |

**Scope of the PCI result:** the negative result applies to the tested rate-based weighting on these sparse, short-document instruments. It does not establish a general limitation of distributional statistics (see the addendum, §3).

**Bottom line:**
- On this instrument, posting concentration is a weak, df-correlated signal, and a mostly length-driven one.
- The historical ResoRank entropy is essentially document frequency (Spearman 1.0 for terms that occur once per document; 0.97 overall). It weights the most common query word highest, and rare anchors lowest.
- The only arms that moved aggregate ranking (E3b and E4) did so through a small additive coverage term, which acts as a near-tie breaker. The entropy content of E4 added nothing measurable beyond that coverage term.

## 1. Parent reproduction and preservation

- **E0 matches Flight 02's V3-AB exactly:** S01 per-query deliveries, plus per-query completeness on all three Gate-3 sets (identity checks true). Metrics match the reference: R@10 0.713, nDCG 0.810, evidence recall 0.839, 130/880 delivered, V02 936, G-E 135, multi-witness 144/144, role-swap 48/48.
- **Golden digests:** 7,120 checked, 0 mismatches. **Historical parity:** 7,200/7,200.
- **Tests:** 31 unit, 11 GEN-ACQ gates, 6 V3 gates and 5 new entropy gates all pass.
- **Untouched:** `StageTelemetry` stays at 512 B (entropy observations use a separate `EntropyDiagnosticSummary`). `engine.rs` and `pack_eval.rs` are unchanged.

## 2. Implementation

| Element | Where |
|---|---|
| `EntropyArm` and PCI math (`PostingAccumulator`, `finalize_pci`), historical statistic, β, diagnostic summary | `src/entropy_math.rs` (new) |
| Index-time statistics per channel (lit, alias, stem, compound), never pooled | `DenseIndex::compute_entropy_index`, run only for entropy arms |
| Per-query preparation: PCI weights, PCI lexical bound, representative `E_g`, additive coefficient | `entropy_prepare_query`, once per query, using fixed arrays |
| E1 / E2 scoring over recorded winners; E3/E4 additive term after coherence | `v3_build_pool`, positional loop |
| Measurement | `gen-acq-v01-bench --entropy-mu`, `--entropy`; `tests/entropy_gates.rs` |

**Physical occurrences.** Occurrences are counted as distinct `(field, position)` pairs per term and document. The mapping is:

| Channel | One occurrence is… |
|---|---|
| lit | a token |
| stem | an eligible, non-protected token, mapped to exactly one inflection key |
| alias | a whitespace span |
| compound | a raw span, which produces one surface key and one identity key as separate terms (never summed) |

Duplicates removed: 0. Raw PCI values outside the mathematical range before clamping: 0 in every channel.

**No query-path entropy work.** There is no per-document entropy recomputation, no query-path logarithm on precomputed term statistics, no HashMap cache in the scoring loop, and no global allocator.

## 3. Bounds

`S_max = (B_lex · coherence_bound + κ) · adjustment_bound`, where:
- κ is the per-query additive coefficient, valid because C_B ≤ 1;
- B_lex is B(q), or for E2, B_PCI = (k1+1) Σ_g max(max_e q_e·IDF(e)·h(e), Σ_additive q·IDF).

Raw ratios are checked before clamping. There were 0 violations across 6,000 V02 runs (5 arms × 1,200) and on every S01 and Gate-3 query.

## 4. S01 results

| Arm | R@10 | nDCG@10 | Relevant precision | Grade 0 | Unrelated | Rank-1 id collisions | Relevant delivered / items | Evidence recall | Acquire µs | p95 µs |
|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| SQLite FTS5 | 0.740 | 0.797 | 0.275 | 290 | 259 | 3 | — | — | — | 725 |
| GEN (frozen) | 0.594 | 0.694 | 0.326 | 184 | 161 | 6 | 95 / 358 | 0.613 | 15.6 | 38.9 |
| **E0 V3-AB** | 0.713 | 0.810 | 0.246 | 301 | 272 | 1 | 130 / 880 | 0.839 | 23.6 | 51.1 |
| E1 PCI-C | 0.713 | 0.810 | 0.246 | 301 | 272 | 1 | 130 / 880 | 0.839 | 26.7 | 64.8 |
| E2 PCI-L | 0.713 | 0.810 | 0.246 | 301 | 271 | 1 | 130 / 880 | 0.839 | 26.4 | 53.2 |
| E3a ADD-UNIT | 0.708 | 0.810 | 0.248 | 300 | 270 | 1 | 130 / 880 | 0.839 | 26.0 | 51.2 |
| E3b ADD-MEAN | **0.721** | **0.811** | 0.251 | 299 | **269** | 1 | 130 / 880 | 0.839 | 24.5 | 55.0 |
| E4 RESO-ENT | **0.721** | **0.811** | 0.251 | 299 | **269** | 1 | 130 / 880 | 0.839 | 24.6 | 51.4 |

- **Columns:** "Acquire µs" is the median over 11 sweeps of the per-query mean acquire/score stage time. p95 is the median over 11 sweeps of per-query warm p95.
- **Noise:** the E1 p95 (64.8 µs) is an outlier against its own stage time; host noise is plausible.
- **Recall ceilings:** touched, eligible and structural-pool ceilings are identical for every arm (0.941 / 0.837). No arm discovers previously inaccessible evidence.
- **Delivered evidence matches E0 exactly for E1, E3a, E3b and E4** (same packed set on all 40 queries). E2 changes the delivered set on five queries, one document swap each, with no change in relevant count (see the addendum).

**Changes against E0 (S01, 40 queries):**

| Arm | Queries changed | nDCG up / down | Structural-pool swaps | Additive / S0 (median) |
|---|---:|---|---:|---:|
| E1 | 2 (within-top-10 order only) | 0 / 0 | 0 | — |
| E2 | 17 | 1 / 1 | 5 queries, 5 in / 5 out | — |
| E3a | 30 | 5 / 6 | 0 (E0 pool by construction) | 0.199 |
| E3b | 18 | 4 / 2 | 0 | 0.052 |
| E4 | 18 (same set as E3b) | 4 / 2 | 0 | 0.050 |

**Per stratum.** Additive arms help polarity/modality (recall 0.65 → 0.69) and identifier cross-notation (nDCG 0.869 → 0.877). They slightly hurt complementary evidence (nDCG 0.701 → 0.692). E3a also drops reversed-role recall (0.62 → 0.54).

### What moved documents (examples; full tables in the summary and results)

- **Q29** (identifier cross-notation, E3b/E4 +0.049): DOC-003 (grade 2, two matched groups) moves past DOC-078 (grade 0, one matched group). Their E0 scores were tied at 1.57. The additive coverage term breaks the tie.
- **Q37** (complementary, −0.036): the additive term reorders inside the top 10 against the graded order. The largest `E_g` values belong to `c` (1.00), `phoenix` (0.60) and `merge` (0.57). The rare anchors `operational` and `why` get 0.06.
- **Q17** (reversed role, E3a −0.038): at full strength (~21% of score), DOC-072 (grade 0, three matched groups) displaces DOC-095 (grade 1, two matched groups). The query's visible groups include generic words (`is` twice, `the`), so additive coverage can reward matching them.

## 5. Distributional diagnostics (S01 index, 150 documents)

| Channel | Terms | df ≥ 2 | J̃ rate (median / p90 / max) | Spearman J̃ vs IDF | Raw vs rate | NTF vs rate |
|---|---:|---:|---|---:|---:|---:|
| lit | 2,435 | 983 | 0.018 / 0.041 / 0.122 | −0.50 | 0.32 | 0.96 |
| stem | 1,218 | 591 | 0.019 / 0.041 / 0.102 | −0.50 | 0.22 | 0.97 |
| compound | 917 | 206 | 0.005 / 0.036 / 0.073 | −0.49 | 0.42 | 0.89 |
| alias | 316 | 62 | 0.009 / 0.037 / 0.069 | −0.26 | 0.34 | 0.88 |

- **By df cohort** (lit, median J̃): df 2 → 0.002; df 3–4 → 0.019; df 5–9 → 0.025; df 10–19 → 0.026; df 20–37 → 0.028; df ≥ 38 → 0.039.
- **Why J̃ is small:** J ≤ ln m, so J̃ ≤ ln m / ln N, and most supports are small. Documents are short (median 36 tokens) and most terms occur once per document.
- **Most concentrated terms (df ≥ 3):** numerals (`0`, df 45, J̃ 0.122) and short tokens. `quora` has J̃ 0.102 against a raw J̃ of 0.011, so its concentration comes from document lengths, not from repeated use.
- **By term type:** identifier-like terms have median J̃ 0.007, word-like terms 0.019, and the six generic terms (df/N > 0.25) 0.039.
- **Historical statistic:** Spearman H_R vs df is 1.0 for terms whose every posting has tf = 1, and 0.965 over all lit terms. With f ≥ 1, each posting adds roughly a constant `−σ ln σ`, so H_R ≈ c·df, as the spec anticipated in micro-instrument 8.

## 6. Historical structural instruments

| Set | GEN | E0 | E1 | E2 | E3a | E3b | E4 |
|---|---:|---:|---:|---:|---:|---:|---:|
| V02 complete / 1,200 | 904 | 936 | 936 | 936 | 936 | 936 | 936 |
| G-E complete / 144 | 135 | 135 | 135 | 135 | 135 | 135 | 135 |
| V02 role-swap delivery; positive margins | 44; 48 | 48; 48 | 48; 48 | 48; 48 | 48; 48 | 48; 48 | 48; 48 |
| V02 multi-witness / 144 | 144 | 144 | 144 | 144 | 144 | 144 | 144 |
| Insufficient: non-empty delivery | 256/256 | 256/256 | 256/256 | 256/256 | 256/256 | 256/256 | 256/256 |
| Zero-overlap: non-empty / 24 | 4 | 7 | 7 | 7 | 7 | 7 | 7 |

All entropy arms show **0 regressions and 0 improvements against E0** on every historical set. Against frozen GEN, E0 and every arm carry Flight 02's +32 V02 gains and no losses.

## 7. Micro-instruments (all pass; mathematical behaviour, not effectiveness)

1. Same df and total occurrences, different distribution: J differs (0 vs > 0.1).
2. Equal occurrence rates in unequal-length documents: rate-PCI 0 (< 1e-12 in math tests, < 1e-6 through the index); raw PCI > 0.
3. Singleton support: h = 1. 4. Uniform distribution: h = 1. Empty support or N ≤ 1: neutral.
5. Concentration at fixed support raises J monotonically, bounded by ln m; h stays in [1, 2].
6. Aliases of one occurrence add no mass: compound surface and identity keys count 1 each; lit and stem counts reflect physical tokens.
7. Empty or entirely OOV queries: no candidates, κ = 0.
8. Historical H_R at tf = 1 is linear in df (ratios 10 and 100 to tolerance).
9. One visible group: ΣE_g = 1, and E4 equals E3a exactly.
10. Bounds hold (0 violations), output is deterministic, and the additive arms keep the E0 structural pool on all 1,200 V02 queries.

## 8. Deviations, defects and limits

- **Harness amendment:** the first measurement run aborted in the Gate-3 identity check, which looked up E0 by display name rather than engine label. The lookup was fixed and the lock amended. The aborted run printed S01 aggregate lines before failing, and the amendment records this. Arms, μ, metrics and engine source are unchanged.
- **Historical statistic order:** upstream sums in HashMap iteration order (f32). Here the sum runs in deterministic document order, as the spec requires, so the last bits of f32 can differ from upstream.
- **Additive groups:** under COMPOUND_V02 the parent has none. E2 would apply the neutral multiplier to them and count them; the count is 0.
- **Short-document variability:** rate-PCI on short documents mostly encodes length dispersion. This is the limitation the specification flagged, now quantified.
- **Exposure:** all instruments are previously exposed developmental material. These results are not transfer evidence.

## 9. What this suggests for review (not acted on)

- PCI might behave differently on longer documents, where tf > 1 is common and supports are larger. S01 cannot test that; Gate 4 or a longer-document corpus could.
- The useful mechanism observed is additive coverage at small scale (E3b), not entropy. If pursued, it should be its own attributable arm, with scale as the only variable.
- The historical entropy behaves as a document-frequency weight, so E4-style modulation would need a different statistic before it could carry specificity information.

No coefficient sweep, composition, or further optimization was run.

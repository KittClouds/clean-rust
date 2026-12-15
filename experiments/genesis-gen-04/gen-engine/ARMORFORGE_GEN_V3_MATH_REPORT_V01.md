# GEN Engineering Flight 02 · GEN-V3-MATH-00 — The Three Laws of Computational Retrieval

**Nature:** an exploratory investigation of GEN's mathematics on previously exposed developmental material (NEON S01; GEN-04 Dev V02; GEN-00 G-E and unobservable). It is proposed, AI-only, single-operator evidence: not independently reviewed, not a product certification, and not a pass/fail verdict. Gate 4 was not touched.

**Frozen before measurement:** [`results/GEN_V3_MATH_LOCK_V01.json`](results/GEN_V3_MATH_LOCK_V01.json) (`832143da…`) holds the arms, constants, eligibility contract, bound derivation and source hashes. Results are in [`results/GEN_V3_MATH_RESULTS_V01.json`](results/GEN_V3_MATH_RESULTS_V01.json), with complete per-query S01 delivery and diagnostics and per-query Gate-3 tuples.

## Headline findings

1. **Law I helps a little, consistently.** Continuous accessibility gives the best top-10 ranking of any GEN arm: V3-A at Recall@10 0.715, nDCG@10 0.815, 268 unrelated. Its main effect is +0.007 recall, +0.007 nDCG and −2.5 unrelated. It is still above FTS5's 259 unrelated, and it does not change delivery outcomes.
2. **Law II's value is in delivery depth, not top-10 discrimination.** Structural depth 24 versus 10:
   - top-10 quality barely moves (main effect +0.002 recall, −0.005 nDCG);
   - delivered relevant evidence rises from 99–101 to 129–130, and evidence recall from 0.70 to 0.84;
   - delivered-packet precision falls from 0.25 to 0.15, because menus grow from about 10 to about 22;
   - on G-E, depth 10 loses 7 complementary second witnesses to truncation, and depth 24 loses none.
3. **Bounding the pool before structural scoring improved historical delivery: an unexpected discovery.** All four fixed-delivery V3 arms complete 936/1,200 V02 queries against v02's 904, with 0 regressions.
   - Role-swap delivery rises from 44/48 to 48/48, with 48/48 positive margins.
   - All 32 gains were queries where v02 had the witness in its pool but dropped it at the M01.3 menu. A bounded pool changes M01.3's normalization (`max_v2`, `m_pool`) and the witness gets into the menu.
4. **Law III trades evidence recall for precision.** Bounded scores are too compressed for the frozen thresholds.
   - On S01 against V3-AB (130 relevant / 880 items, precision 0.148), **V3-ABC** delivers 35 relevant in 41 items (precision **0.854**, evidence recall 0.393) and **V3-AB-Ratio** delivers 21 in 29 (precision 0.724, recall 0.205, with 21 empty deliveries).
   - Both lose every complementary set (0/4 on S01, 0/144 V02 multi-witness). V3-ABC loses 168 V02 and 15 G-E complete deliveries, all attributed to adaptive selection.
   - Both still deliver on all 16 insufficient-evidence queries, so stopping does not act as abstention.
   - **Cause:** the valid S_max(q) is loose, so the median per-query maximum Ŝ is 0.077 (max 0.321). Ŝ therefore cannot reach the 0.08 rank-1 floor for about half the queries, and marginal utility stops after one item (`Threshold` on 40/40 queries).
5. **The bounds hold.** There are 0 violations in 7,200 V3 V02 query runs (unit test) and on every S01 and Gate-3 query. The maximum L̂ is 0.54 and the maximum Ŝ is 0.32; raw ratios were checked before any clamping.

## 1. Preservation

- **Golden outputs:** recorded *before* any V3 code in [`results/GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json`](results/GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json). There are 7,120 per-query SHA-256 digests of scored pool (IDs and f64 score bits), menu, packed IDs and delivery accounting, for frozen GEN, GEN-ACQ v01, v01.1, v02 and v02+META across S01, V02, G-E and the unobservable packet. Re-verified after integration: **0 mismatches** (`gen-golden verify`).
- **Historical parity:** 7,200/7,200 for the six frozen profiles. `src/engine.rs` and `src/pack_eval.rs` are byte-identical to their frozen hashes.
- **Tests:**
  - 22 unit tests, including 6 new `v3_math` tests;
  - 11 GEN-ACQ gate tests;
  - 6 new V3 gate tests: eligibility union, smooth vs tiered ordering, zero-visible queries, deterministic and feasibility-aware utility, identifier boundaries, and bounds plus capacities on all V02 queries for all six arms;
  - `cargo fmt --check` is clean.
- **Telemetry:** `StageTelemetry` is unchanged at 512 B. V3 observations live in the separate `V3DiagnosticSummary`, held in caller-owned scratch.
- **Defect correction:** one engineering defect was fixed transparently during implementation, before the lock. In the lexical bound, an additive-fragment group was double-counted; the bound became `max(best, Σ additive)`. No outcome-informed mathematical change was made after measurement.

## 2. Implementation

| Element | Where |
|---|---|
| `V3Config` arms, constants, `V3DiagnosticSummary`, coverage / Jaccard / utility / cost / bound functions | `src/v3_math.rs` (new) |
| Common eligible inventory, K_A then K_R before positional coherence, smooth or tiered order, bound checks, ordering-change counts, Law III delivery, then the unchanged packer | `src/direct_runtime.rs` (`v3_build_pool`, `v3_finish_scoring`, `v3_deliver_into`), entered only when `v3.is_some()` |
| `GenEngine::build_v3` and V3 accessors | `src/pipeline.rs` |
| Measurement | `gen-acq-v01-bench --v3`, `gen-golden`, `tests/v3_math_gates.rs` |

**Eligibility contract:** the inventory is {C_vis ≥ 0.20} ∪ {0 < C_vis < 0.20 ∧ min_g df/N ≤ 0.25 ∧ C_vis ≥ 0.08}. Rarity is never applied to Tier 1. Tier provenance is retained. The Tier-2 slot bound is not applied inside the inventory. Zero-visible queries produce no candidates.

**Bound derivation** (from `build_postings` and the positional loop in `search_into_impl`):

- **Lexical bound.** `B(q) = (k1+1) Σ_{g∈V} max(max_e q_e·IDF(e), Σ_additive q_e·IDF(e))`. This holds because each posting impact `IDF·(k1+1)·wtf/(k1+wtf)·damp` is below `IDF·(k1+1)`.
- **Full-score bound.** `S_max = B · (1 + w_prox + w_ord·max(1, M05.2 bonus) + w_phr + w_seg) · max(1, stale factor)`, which equals `2.0·B` for GEN. It holds because the admission factor (C² or γ+(1−γ)C²) is at most 1, the coherence components are each at most 1, and the M06 multipliers are at most 1.
- This bound is **valid but loose** (finding 4).

## 3. S01 — retrieval before adaptive delivery (menu top 10)

| Arm | R@10 | nDCG@10 | Slots | Relevant precision | Grade 0 | Unrelated (share) | Rank-1 id collisions | Complete sets |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| SQLite FTS5 | 0.740 | 0.797 | 400 | 0.275 | 290 | 259 (64.7%) | 3 | 3/4 |
| QPS V2.01 | 0.597 | 0.696 | 273 | 0.330 | 183 | 160 (58.6%) | 6 | 3/4 |
| GEN (frozen) | 0.594 | 0.694 | 273 | 0.326 | 184 | 161 (59.0%) | 6 | 3/4 |
| GEN-ACQ v02 (native) | 0.705 | 0.808 | 399 | 0.248 | 300 | 272 (68.2%) | 1 | 3/4 |
| V3-0 (tiered, K_R 10) | 0.705 | 0.808 | 399 | 0.248 | 300 | 272 | 1 | 3/4 |
| **V3-A (continuous, 10)** | **0.715** | **0.815** | 399 | **0.253** | 298 | **268 (67.2%)** | 1 | 3/4 |
| V3-B (tiered, 24) | 0.710 | 0.803 | 399 | 0.246 | 301 | 273 | 1 | 3/4 |
| V3-AB (continuous, 24) | 0.713 | 0.810 | 399 | 0.246 | 301 | 272 | 1 | 3/4 |

V3-AB-Ratio and V3-ABC share V3-AB's menu, so their top-10 metrics are identical by construction. The `unrelated` tag is not all non-relevance; grade 0 is the broader count.

**Accessibility × depth factorial** (A = continuous, B = depth 24):

| Metric | V3-0 | V3-A | V3-B | V3-AB | Main A | Main B | Interaction (DoD) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Recall@10 | 0.705 | 0.715 | 0.710 | 0.713 | +0.007 | +0.002 | −0.008 |
| nDCG@10 | 0.808 | 0.815 | 0.803 | 0.810 | +0.007 | −0.005 | −0.000 |
| Unrelated top-10 | 272 | 268 | 273 | 272 | −2.5 | +2.5 | +3 |
| Delivered relevant | 99 | 101 | 129 | 130 | +1.5 | +29.5 | −1 |
| Evidence recall | 0.705 | 0.715 | 0.838 | 0.839 | +0.006 | +0.129 | −0.010 |

**Composition:** the two laws are close to additive, with a slightly negative interaction. Continuous accessibility's ranking gain is largest at depth 10.

**Visibility, eligibility, admission, scoring:**

- Across 40 queries, 1,161 candidates were eligible (all admitted: K_A = 150 never binds). Of those, 399 were structurally scored at K_R 10 and 880 at K_R 24.
- Recall@10 oracle ceilings: touched 0.941; admitted pool 0.705 (V3-0), 0.715 (V3-A), 0.836–0.837 (depth 24).
- **First failing boundary for undelivered relevant passages:**

  | Boundary | V3-0 | V3-AB |
  |---|---:|---:|
  | Not touched | 15 | 15 |
  | Not eligible | 16 | 16 |
  | Structural depth K_R | 36 | 5 |
  | Adaptive selection (V3-ABC) | — | 95 |

  Under V3-AB, 32 relevant passages sit in the menu below rank 10.
- **Structural scoring reorders:** rank changes and pairwise inversions are 103 / 65 (V3-0), 195 / 167 (V3-A), 360 / 294 (V3-B) and 563 / 800 (V3-AB). Wider and smoother pools give positional coherence more to reorder.

## 4. S01 — delivered evidence (byte and item budgets; S01 has no token budget)

| Arm | Items | Bytes | Relevant delivered | Packet precision (micro / macro) | Evidence recall | Empty | Coverage menu → delivered | Stop reasons |
|---|---:|---:|---:|---|---:|---:|---|---|
| GEN (frozen) | 358 | 171,353 | 95 | 0.265 / 0.318 | 0.613 | 1 | — | — |
| GEN-ACQ v02 | 404 | 171,626 | 99 | 0.245 / 0.245 | 0.705 | 0 | — | — |
| V3-0 | 399 | 168,432 | 99 | 0.248 | 0.705 | 0 | 0.945 → 0.945 | — |
| V3-A | 399 | 145,339 | 101 | 0.253 | 0.715 | 0 | 0.941 → 0.941 | — |
| V3-B | 880 | 387,210 | 129 | 0.147 | 0.838 | 0 | 0.986 → 0.986 | — |
| V3-AB | 880 | 372,972 | 130 | 0.148 | 0.839 | 0 | 0.980 → 0.980 | — |
| **V3-AB-Ratio** | 29 | 5,901 | 21 | **0.724** / 0.763 | 0.205 | **21** | 0.980 → 0.328 | first-below-floor 21, ratio-cut 19 |
| **V3-ABC** | 41 | 9,814 | 35 | **0.854** / 0.872 | 0.393 | 1 | 0.980 → 0.503 | threshold 40 |

Utility evaluations totalled 1,721. Selected-but-undelivered was 0 for V3-ABC, because the selection reserves text and attachment bytes. Ratio selections also fit the budget.

## 5. Historical structural investigation (original budgets, LegacyForMenuDepth)

| Packet set | Arm | Complete | Regressions vs GEN / v02 (attribution) | Role-swap delivery; positive margins | Multi-witness complete | Insufficient: non-empty delivery | Zero-overlap: non-empty |
|---|---|---:|---|---|---|---|---|
| V02 (1,200) | GEN / v02 | 904 / 904 | — | 44/48; 48/48 | 144/144 | 240/240 | — |
| V02 | V3-0, V3-A, V3-B, V3-AB | **936** | 0 / 0 (+32 improvements) | **48/48**; 48/48 | 144/144 | 240/240 | — |
| V02 | V3-AB-Ratio | 768 | 168 / 168 (adaptive selection) | 48/48; 48/48 | **0/144** | 240/240 | — |
| V02 | V3-ABC | 736 | 168 / 168 (adaptive selection) | 44/48; 48/48 | **0/144** | 240/240 | — |
| G-E (144) | GEN / v02 | 135 | — | — | 39/48 | — | — |
| G-E | V3-0, V3-A (K_R 10) | 128 | 7 / 7 (**structural depth**) | — | 32/48 | — | — |
| G-E | V3-B, V3-AB (K_R 24) | 135 | 0 / 0 | — | 39/48 | — | — |
| G-E | V3-AB-Ratio, V3-ABC | 120 | 15 / 15 (adaptive selection) | — | 24/48 | — | — |
| Unobservable (40) | every arm | 0 | 0 | — | — | 16/16 | 4 (GEN) / 7 (all others) |

**Attribution:**

- **32 V02 improvements:** M06.1 adversarial 24, M05.2 adversarial 4, M05.2 opportunity 4. Every one had failed in v02 at menu selection, with the witness pooled but not in the menu.
- **168 V3-ABC regressions:** M01 opportunity, adversarial and composition 48 each, plus M06.1 opportunity 24. All are multi-witness families, lost to adaptive selection, not to correspondence or implementation defects.
- **The 7 G-E losses at K_R 10** are intentional-pool-size losses (complementary second witnesses ranked beyond 10). No loss was attributed to eligibility or correspondence.

## 6. Computational resources

Execution order: FTS5 and QPS (single pass), then GEN, v02, V3-0, V3-A, V3-B, V3-AB, V3-AB-Ratio, V3-ABC. Each arm ran build → capture → determinism replay → per-stage allocation pass → 11 timed sweeps. Latency is warm per-query, median of 11 sweeps.

| Arm | p50 µs | p95 µs (sweep range) | Index | Build ms |
|---|---:|---|---:|---:|
| GEN | 15.2 | 38.8 (38.3–44.6) | 302 KB | 6.3 |
| v02 | 22.8 | 26.8 (25.8–36.7) | 512 KB | 9.2 |
| V3-0 | 24.4 | 30.0 (28.5–35.8) | 512 KB | 8.7 |
| V3-A | 24.6 | 31.0 (28.4–38.4) | 512 KB | 8.7 |
| V3-B | 41.3 | 51.2 (50.5–63.5) | 512 KB | 9.1 |
| V3-AB | 39.3 | 49.6 (49.3–66.7) | 512 KB | 9.0 |
| V3-AB-Ratio | 30.3 | 38.6 (38.1–48.5) | 512 KB | 8.3 |
| V3-ABC | 34.7 | 44.7 (44.0–73.8) | 512 KB | 9.3 |
| FTS5 (single pass) | — | 656 | — | — |

- **Allocations:** whole-query allocations are 70.3 calls/query for every arm; these are inherited from tokenization and the alias parser. **Delivery plus packing allocations are 0 for every arm**, including both Law III policies.
- **Scratch:** warm scratch capacity is stable for every arm, covering the core and V3 buffers.
- **Cost of depth:** about +20 µs at p95, buying the deeper delivery inventory.

## 7. Capability frontier

| Objective | Best observed | Cost |
|---|---|---|
| Top-10 ranking (nDCG / unrelated) | V3-A: 0.815 / 268 | none measurable (~+4 µs over v02) |
| Evidence recall and complementary retention | V3-AB / V3-B: 0.84; G-E 39/48; V02 multi-witness 144/144 | packet precision 0.15; about 2× bytes; +20 µs |
| Delivered-packet precision | V3-ABC: 0.85 (Ratio 0.72) | evidence recall 0.39 / 0.21; all complementary sets lost; no abstention gain |
| Historical complete delivery | any fixed-delivery V3 arm: 936/1,200 (+32 over v02) | depth 10 loses 7 G-E complementary queries |

**No single arm dominates.** The two retrieval laws compose almost additively. Law III's frozen constants sit on the high-precision, low-recall end of the frontier. That is mainly because the valid S_max bound compresses Ŝ into roughly [0, 0.32]: the bound is mathematically valid, but too loose to give the frozen thresholds their intended meaning.

## 8. Open questions for scientific review (not acted on)

1. A tighter, still-valid S_max (for example, per-query attainable coherence) would change Ŝ's scale, and with it the effect of the 0.08 and 0.35 thresholds and of `a·Ŝ` in the utility.
2. Complementary witnesses carry little marginal lexical coverage once one witness covers the query groups. ΔF as defined cannot see "independently necessary" evidence.
3. The M01.3 normalization effect behind the 32 V02 improvements deserves its own controlled arm.
4. None of the arms abstains on the 16 insufficient-evidence queries.

Any change addressing these would be an outcome-informed, separately versioned mathematical change. None was made, and no further optimization cycle has been started.

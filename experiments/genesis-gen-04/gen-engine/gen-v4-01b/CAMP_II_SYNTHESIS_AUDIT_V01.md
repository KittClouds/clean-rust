# Camp II "Search Physics" synthesis: source and record audit (V01)

**Date:** 2026-12-01
**Audited input:** pasted research-hold synthesis "Camp II · Search Physics" (independent synthesis, 9 sections plus disposition).
**Audit scope:** checks each checkable claim against the GEN source on disk and the V4-01B records. Nothing was built, run or changed. No code, status or authority change. Not a verdict on any population.
**Status:** audit note. Proposed evidence only. Not human-adjudicated; one AI auditor, single pass.

## Sources read

- Reference tree (cap-32 FOB base that V4-01B was patched from): `experiments/genesis-gen-04/gen-engine-fob-v4-ref/src/direct_runtime.rs`. Cited as `ref:LINE`.
- Isolated V4-01B tree: `experiments/genesis-gen-04/gen-engine-v4-01b/src/`. Cited as `v4-01b:LINE`. Line numbers differ between trees; the symbols are the same.
- V4-01B records: `gen-v4-01b/raw/*`, `V4_01B_RESOURCE_MEASUREMENTS_V01.json`, `V4_01B_FINDINGS_V01.md`, `V4_01B_COMPETITIVE_RESULTS_V01.json`, `make_timing_bin.py`.
- Gate 4 frozen question set `gate4-v02/questions_v02/QUESTION_SET_R23_FROZEN.json` (60 questions, read only for the count).
- FOB Expedition 0 resource record `gen-engine/fob-v4/bench-dev/SCALE_DEV_V01_BASELINE_RESULTS.json` (sha256 a39c588b…, matches the registered artifact) and the counting-allocator harness `gen-engine-fob-v4/src/bin/fob0c_scale.rs`. Added in v02 after a correction from the operator.

## Summary

- **Confirmed from source:** group-at-a-time traversal; lexical accumulation as incremental deltas in f32; winner storage as separate per-slot arrays (SoA); posting lists sorted by internal doc index; window-local exact top-k merge theorem (given a strict total order); all the arithmetic in sections 4, 6 and 8.
- **Confirmed for the certified path only:** winner score and winner quality have no reader after same-group accumulation on the path V4-01B certifies. Later readers exist on menu, packing, evidence and entropy paths.
- **Corrected:** winner kind is not "cold" across the whole pipeline. It is written on every replacement, and read later by eligibility and structural scoring. It is cold only for the scoring decision itself (see section 2).
- **Resource dominance, corrected:** the retained-memory evidence originates in FOB Expedition 0, not V4-01B. At 100K mixed, FOB records index retained 249.84 MB and workspace retained 54.72 MB (`gen-engine/fob-v4/bench-dev/SCALE_DEV_V01_BASELINE_RESULTS.json`, rows[S2], V3-A and V3-AB). Derived: dense winner payload 51.20 MB and 93.6% of workspace. Disposition: resource dominance supported by FOB accounting; hardware bottleneck remains uncharacterized. V4-01B itself recorded no retained-workspace bytes (`FINDINGS_V01.md` line 86).
- **Arithmetic error in the window laboratory:** the synthesis's own window bound excludes a 2,048-document window from a 256 KiB budget (correct value: 1,669 documents). See section 3.
- **Reconciliation:** timing and correctness passes disagree on work counts. Part of the cause is identified. A residual of 251 on the exhaustive arm is not explained by the records.

## 1. Hardware diagnosis

| Synthesis claim | Audit finding | Status |
|---|---|---|
| Dense winner storage dominates workspace memory | FOB Expedition 0, 100K mixed, V3-A and V3-AB: workspace retained 54.72 MB, measured by a counting global allocator in `gen-engine-fob-v4/src/bin/fob0c_scale.rs` (`ws_retained = CUR - index_retained`, lines 244-250). Requested live bytes, not RSS and not cache residency. Derived winner payload 51.20 MB (= 100,000 × 32 × 16 B; `MAX_GROUPS = 32`, `ref:299-301`), so 93.6% of workspace. Per-document scalars are about 29 B, against 512 B of winner allocation per document. | **Supported** by FOB accounting. The 51.20 MB and 93.6% figures are derived, not directly recorded. |
| Working sets may exceed cache capacity; 100K index + workspace exceed 96 MiB L3 | FOB Expedition 0 retained allocation at 100K mixed: index 249.84 MB + workspace 54.72 MB = 304.56 MB (about 290 MiB), against 96 MiB of L3. Retained allocation is not the per-query working set, which was not measured. | **Retained allocation exceeds L3 by FOB accounting.** The per-query working set against cache capacity is not established. |
| Large queries traverse substantial portions of the index | In the ubiquitous 10K developmental corpus, the per-query records checked (Q000, Q001 in `raw/scale/S5_docs10k_len64_ubiquitous_g8.json`) show `touched: 10000`, i.e. every document. Only two queries were inspected. | **Supported** for that regime; the full set was not checked. |
| Three winner arrays triple cache-line traffic | Score, quality and kind are three separate `Vec`s (`ref:236-238`). The update path reads score on every posting and writes score, quality and kind on each replacement. Lines per update were not measured. | Not measured. |
| Packed winner slots improve latency | No layout was tried. | Untested. |
| AoS vs SoA as a controlled kernel question | Current layout is SoA. Section 2 below favours a group-local split over either AoS or SoA. | Agree: investigate. |

**Correction on allocation size.** The synthesis models winner state as `16·N·g`. The code allocates `16·N·MAX_GROUPS` with `MAX_GROUPS = 32`, whatever the query's group count. At g = 8 the allocation is 4× the synthesis model. Any memory argument must use the allocation actually made, or change the allocation to the live group count.

**Scale limit.** `MAX_GROUPS = 32` is a compile-time constant. The 128-group projection in the synthesis cannot be run by the current engine without changing the constant and quadrupling the winner allocation. V4-01B recorded three `QueryTooLarge` refusals on groups-32 SCALE configurations (`RECEIPT_V01.json`, blockers). One R23 question (Q43) was refused with `QueryTooLarge` in the correctness pass.

## 2. Temporal sparsity and liveness

### 2a. Traversal and accumulation (confirmed)

Group loop, then term loop, then posting loop (`ref:1718`, `ref:1728`, `ref:1732`). Every update for group g completes before group g+1 begins. The synthesis's precondition holds.

Accumulation for a replacement (`ref:1766-1805`):

- `lexical[di] += cand_sc - prev_sc` (`ref:1801`). Additive fragments use `lexical[di] += cand_sc` (`ref:1755`).
- `cov_weight[di] += (q - prev_q) * r_norm` (`ref:1802`). The coverage delta can be negative, which confirms the synthesis's non-monotone example (4.0 → 6.0 lexical while quality falls 1.00 → 0.75).
- `lexical` and `cov_weight` are `f32` (`ref:234-235`). The synthesis notes that the sum need not be bit-identical to the max-per-group form. That is correct, and the difference is in f32 rounding, so any reordering must preserve the delta sequence.

### 2b. Liveness table, checked against the source

The table below is scoped to the **certified competitive path** (`competitive_scan`, `v4-01b:1924`, which calls `structural_score_one`, `v4-01b:1565`). Later readers on other paths are listed separately.

| State | Synthesis's proposed last use | Finding on the certified path | Later readers on other paths |
|---|---|---|---|
| Winner score | End of group accumulation | **Confirmed.** Read only in same-group updates (`v4-01b:2247`, `2255`, `2299`). Not read by `competitive_scan` or `structural_score_one`. | Menu (`v4-01b:2492-2555`), packing (`2662-2740`), evidence (`2599`, `2619`), entropy lexical (`ref:3534`), diagnostics export (`pipeline.rs:362` in ref). |
| Winner quality | End of group accumulation | **Confirmed.** Read in same-group updates (`v4-01b:2279`, `2296`). | Coverage for delivery `v3_set_coverage` and `v3_group_mask` (`v4-01b:3006-3023`), entropy PCI coverage (`ref:3519`). |
| Winner kind | Structural evaluation; check eligibility and IDF | **Partly confirmed, partly corrected.** Written on every replacement (`v4-01b:2301`). During accumulation it is read only for acquisition counters (`v4-01b:2257-2264`). The `literal_first` control branch is inactive: V3 arms use `AcqV01Config::gen_acq_v02()` (`v4-01b/v3_math.rs:107`), whose stem policy is `MaxImpact` (`acq_v01.rs:138`). Later it is read by eligibility `min_df_ratio` (`v4-01b:1079`) for tier-1 candidates with `0 < cov < floor`, and by `structural_score_one` for positional occurrences (`v4-01b:1579-1589`). | Delivery paths as above. |
| Lexical accumulator | Acquisition ordering | Per-document scalar. Read by pool construction for every touched document. Keep. | |
| Coverage weight | Eligibility and scoring | Per-document scalar. Read by eligibility and pool construction. Keep. | |
| Positional correspondence | Structural scoring | Built from winner kind plus `DensePos` entries. Needed by `structural_score_one` for pool candidates. | |

**What this means for the hot/cold hypothesis.** The score-and-quality pair is hot during accumulation, because the replacement decision and the coverage delta read them. Kind is not needed for the scoring decision on the V3 arms. A group-local hot split with kind kept separate is therefore supported by source. Caveat: kind writes still occur on each replacement, and the counter reads must either be kept as telemetry or removed as a declared change.

### 2c. Realization L1 (group-local hot state), checked

The reasoning in the synthesis holds for the certified path:

1. Score and quality for (doc, group g) are read only during group g. A group-local array of one `f32` score and one `f32` quality per document, reset at the start of each group, carries the same values. Storage: 8 B per document, against 8·32 = 256 B per document now.
2. Eligibility needs `min over g of winner_df(final kind_g)`, but only for tier-1 candidates (`0 < cov < floor`). Kind for group g is final once group g completes, and the minimum over groups of an integer df is order-independent. So a per-document running minimum folded at group end (4 B per document) reproduces `min_df_ratio` exactly, without keeping kinds from every group. This is a proof obligation to write down and test, not yet a result.
3. Kinds for pool candidates are still needed by structural scoring. Retaining them at the live group count instead of `MAX_GROUPS` changes the per-document kind allocation from 256 B to 8·g B (64 B at g = 8).

**Analytical figures only, not measured.** Per document, at g = 8: current 512 B (winner) → group-local score/quality 8 B + folded df 4 B + kinds 64 B, about 76 B. This is a model, not an implementation result.

### 2d. Route L2 (deferred reconstruction)

Per-document arithmetic depends only on that document's own postings, taken in group, term and posting order. Posting lists are sorted by document (section 5), so a survivor's winner state can be recomputed by replaying that document's postings per group. The replay performs the same f32 operations in the same order, so it is exact by construction. Cost: about g × terms binary searches per survivor, which for K_A = 150 is small. This is a plausible route and is not yet implemented or tested.

## 3. Window laboratory and the window bound

- abc paper: 8,192 slots × 4 B = 32 KiB (arithmetic correct).
- Winner payload, 2,048 documents × 8 groups × 16 B = 256 KiB (correct). At 128 groups, 4 MiB (correct).
- Synthesis bound: `B ≤ C / (s_doc + g · s_winner)`.

**Inconsistency.** With the per-document scalars counted (29 B from section 1), `s_doc + g · s_winner = 29 + 8 · 16 = 157` B. For C = 256 KiB, `B ≤ 262144 / 157 = 1669`. The laboratory's "2,048 documents fits 256 KiB" holds only for the winner payload with `s_doc = 0`. Its own stated formula gives 1,669. The laboratory did disclose that other live state was excluded, but the figure still shows a fit that the formula does not support.

Kind size: `WinnerKind` has seven variants, six with a `u32` payload (`v4-01b:216-228`), so 8 B (tag plus payload) is expected. Not measured here; `size_of` should be recorded before any memory claim uses 16 B per slot.

## 4. Exact local survivor reduction

**Theorem (verified).** For a strict total order and disjoint windows B_j, `TopK_k(D) = TopK_k(∪_j TopK_k(B_j))`. A document outside its window's top k has k window-mates ranked above it, so it cannot be in the global top k.

**Applicability to V4-01B's frozen arms.** The Continuous-admission arms (V3-A, V3-AB) compute admission and score per document, and the pool is the global top K_A = 150 by `cs`, ordered by `(cs desc, internal index asc)`. Given that order is total and `cs` is not NaN (guarded in V4-01B), the theorem applies, and the global group weights are computed before traversal. So window-local reduction is valid for those arms.

**Not covered.** Tiered admission (V3-B) and GEN-ACQ `tier2_backfill` (`ref:1360-1400`) carry global counts or quotas. The synthesis is right that these need separate proofs.

## 5. Window feasibility and identity order

- Posting lists are built by iterating documents in ascending internal index and pushing one entry per document (`v4-01b:852`, `878`). They are sorted by construction. A windowed traversal can keep one cursor per posting list without an index rewrite. Not tested by a unit check; recommend adding one.
- Documents are sorted by external id at build (`ref:502`, `docs.sort_unstable_by_key(|p| p.id)`). Internal index order is therefore external-id order. The synthesis's caution about document-ID reordering is correct: any windowing must keep this order for the tie comparator.

## 6. Non-linear pruning

- The non-monotone example is arithmetically correct and matches the replacement path (`ref:1766-1805`): raw 8 × quality 0.75 = 6.0 beats 4.0; lexical rises by 2.0; coverage delta is `(0.75 - 1.00) · r_norm`, which is negative.
- The V4-01B certificate bounds the **final** `cs` of the frozen inventory (`K · cs_i`). It does not rely on monotone intermediate winner states, which is the conservative route the synthesis recommends.
- Common terms: `min_df_ratio` means a high-df winner can change eligibility, so ubiquitous postings cannot be skipped without a proof. This is consistent with V4-01B: competitive-10 latency gains appear on R23 and SCALE mixed 10K only, not on ubiquitous (Scientist 1 disposition record).
- The "90% reduction in ubiquitous posting traversal" figure does not appear in the V4-01B records (searched `gen-v4-01b/`). Treat as an unmeasured hypothesis.

## 7. Touched-document estimation

- Independence estimate for 8 lists at 20% df, N = 100,000: `N(1 - 0.8^8) = 83,222.8`. Arithmetic correct.
- Bounds: `max df = 20,000`, `min(N, Σdf) = 100,000`. Arithmetic correct.
- Record check: the two ubiquitous-regime queries inspected (Q000, Q001) touched all N documents, the upper-bound case. Independence would have predicted fewer. Two queries in one regime do not validate or refute the estimator.

## 8. Frontiers

Frontier I (exact acquired-inventory ranking) is what V4-01B certifies, scoped to the frozen K_A = 150 inventory. The synthesis's Frontier III (full eligible inventory) is not what was measured. The certificate scope statement already says "inventory-relative; not corpus-wide". Agreement.

## 9. Receipt reconciliation: why timing and correctness counts differ

| Arm | Timing `structurally_scored_per_sweep` (60 queries) | Correctness total (59 answered) | Difference |
|---|---|---|---|
| A0 (V3-A, K_R = 10) | 590 | 590 (59 × 10) | 0 |
| A1 (V3-AB, K_R = 24) | 1,401 | 1,414 | −13 |
| A2 (exhaustive) | 3,017 | 3,268 | −251 |
| A3 (competitive-10) | 1,466 | 1,452 | +14 |
| A4 (competitive-24) | 2,403 | not extracted | — |

Causes identified from source:

1. **Query count.** Timing runs `QUESTION_SET_R23_FROZEN.json`, which has 60 questions (`make_timing_bin.py` line 268; timing JSON `queries: 60`). The correctness pass also has 60 entries, but Q43 is refused (`QueryTooLarge`). The per-battery summary reports 59 answered. Timing treats a refused acquisition as 0 (`make_timing_bin.py` `acquire_only`, `Err => 0`), so Q43 is zero in both, consistent with A0 matching exactly.
2. **Different metric.** Timing counts `candidate_count()` of the acquisition output (`make_timing_bin.py:113-120`). Correctness counts `evaluated` from the certificate, which includes hard-filter exclusions evaluated before the stop. The two are not the same quantity. For competitive arms they differ by construction.

**Unexplained.** The A2 residual of 251 (3,017 timing vs 3,268 correctness) is not explained by these causes, because on the exhaustive arm both should equal the admitted count. The timing JSON has no per-query output, so the difference cannot be traced from the records. Recommended action: emit per-query counts from the timing binary, then diff against `v4_01b_verify_final.json`. Until then the timing work counts should not be cited as matching the correctness counts.

## 10. Metrology status

- Timing: single host, descriptive, 5 repeats × 31 sweeps × 60 queries = 9,300 samples per arm. Warm p50/p95/p99 and cold first query are recorded.
- V4-01B records allocation counts per sweep, not retained memory (`FINDINGS_V01.md` line 86). Retained bytes come from FOB Expedition 0 (section 1). Keep the two sources separate.
- Costs of posting, accumulation, admission and structural scoring are not separated. The synthesis's metrology request stands.

## Answers to the synthesis's pre-S0 questions

| Investigation | Answer from source and records |
|---|---|
| Group traversal | Yes: every update for group g completes before group g+1 (`ref:1718-1809`). |
| Winner liveness | Score and quality: last used in accumulation on the certified path. Kind: used by eligibility (tier-1 candidates) and structural scoring (pool candidates). Full table in section 2b. |
| Acquisition state | Exact eligibility can be computed without retaining all group kinds, using a per-document running df minimum folded at group end (section 2c, step 2). Needs a written proof and test. |
| Reconstruction | Plausible per survivor by replaying that document's postings in the original order (section 2d). Not implemented. |
| Memory layout | Declared sizes: winner 16 B per slot, allocated at 32 slots per document; scalars about 29 B per document. FOB Expedition 0 measured retained bytes (section 1). Field alignment, access patterns and per-query cache behaviour not measured. |
| Window feasibility | Yes for the Continuous arms: postings sorted by doc, global inputs fixed before traversal, pool is a global top-K_A (section 4-5). |
| Global constraints | Tiered admission and GEN-ACQ tier2 backfill carry global counts or quotas and need separate proofs. |
| Metrology | Partly. Timing and correctness count different quantities (section 9). Cost split by stage not measured. |
| Receipt reconciliation | Partly explained (query count, Q43 handling, metric definition). A2 residual of 251 unexplained. |

## Corrections to record

1. The synthesis's "Winner kind: structural evaluation" is incomplete. Eligibility reads kind for tier-1 candidates before structural scoring.
2. The synthesis's "Dense winner storage dominates workspace memory — Established" is supported by FOB Expedition 0 counting-allocator accounting (workspace 54.72 MB; winner payload 51.20 MB derived, 93.6%). The original audit wrongly said no byte measurement existed. Scope: requested live bytes, not RSS or cache occupancy. Hardware bottleneck remains uncharacterized.
3. Winner allocation is `MAX_GROUPS` (32) per document, not the live group count.
4. The window laboratory's "2,048 fits 256 KiB" contradicts its own bound (1,669).
5. The V4-01B timing and correctness counts are not reconciled for A2; do not cite them as matching.

## Not done

- No implementation, no timing or correctness run, no change to the canonical source.
- No check of the synthesis's Scientist Notebook note (`note_f10b6100b13c411b`); not in the records available here.
- The external papers were not re-read; their arithmetic was checked only as stated.
- Per-query cache residency against the 96 MiB L3 was not measured. Retained allocation exceeding L3 is established by FOB accounting (section 1).

## Scope and authority

This audit does not promote any result, does not authorize V4-SCALE, M_e, Phase II, block skipping, sparse winners or H19, and does not change the scope of the V4-01B certificate (inventory-relative, K_A = 150). Scientist 2 disposition is still absent. Proposed evidence only.

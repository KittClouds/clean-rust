# Camp II research analysis: reconstructable state (O2), touched-only storage (W2) and windowing (V01)

**Status:** research analysis and experimental design. No implementation authority, no operator dispatch, no protected evaluation access, no canonical promotion, no deployment. Every claim is tagged **[E]** evidence (measured here or in a cited record), **[P]** proof (derived here, with its premise named), **[I]** inference (follows from E and P with a stated assumption), **[Q]** prediction (unmeasured), or **[S]** speculation.

**Parent:** W1-H (active-width winner storage, high-water allocation), adopted 2026-12-02. Alternatives and references: W1-E (reclaiming allocation), O1 (fixed-width compact comparator), O-SEL-1 (historical cumulative comparator).

---

## 0. Position after O1 and W1, and what changed in the earlier record

The opportunity ranking in S1c (V4_SCALE_S1C_OPPORTUNITY_MATRIX_V01) was written before O-SEL-1, O-MDF-1, O-DFG-1, O1 and W1. Its ranking is superseded where those flights tested it. Changes that matter for Camp II:

| Earlier claim (source) | Status now | Basis |
|---|---|---|
| Dense winner storage dominates the workspace (synthesis audit §1) | **True for the workspace, false for the engine.** Winner state was 51.2 MB of a 54.7 MB R0 workspace at 100K (FOB), but the engine index is 249.7 MB live. W1-H at width 8 holds 4.0 MB of winner state, 1.6% of engine live. | **[E]** census §2; FOB record |
| Winner allocation is 16 B per slot (synthesis audit §1, §3) | **Correct for the historical layout only** (8 B kind, 4 B quality, 4 B score). **Superseded for the parent:** compact storage is 5 B per slot (4 B score, 1 B ordinal) and W1-H allocates by query width, not by the 32-group capacity. | **[E]** `direct_runtime.rs` layouts; O1, W1 |
| "Window: 2,048 documents fit 256 KiB" (synthesis §3) | Arithmetic error: the stated formula gives 1,669 documents. Still an error under the current layout (see §4.3). | **[E]** synthesis audit §3 |
| Winner kind is cold after scoring (synthesis §2) | **Corrected.** Kind is read by tier-1 eligibility (`min_df_ratio`), tier-2 backfill, structural scoring, coverage, group masks, delivery and entropy PCI. Score and quality have post-loop readers too (menu, pack, evidence, entropy, public borrowed scores). | **[E]** reader map (§1.2) |
| O2 = late materialization of inventory (S1c rank 7) | **Name collision.** This document uses O2 for reconstructable state. The S1c item is the inventory laziness that O-SEL-1 has since adopted. | **[E]** |

---

## 1. Source audit of the current parent

### 1.1 Traversal and accumulation **[E]**

Group loop, then expansion loop, then posting loop, per group (`search_into_impl`, group loop from line ~2420 in W1-H). Winner state for a document is addressed as `slot = doc·stride + g`. Inside the group loop every winner read and write uses the current group's slot (lines 2594–2683: `prev_sc`, `winners_score[slot] = …`, `kind_at(slot, gi)`, `qual_at(slot, gi)`, `write_winner(slot, …)`). The first touch of a document resets the whole row (lines 2583–2584).

### 1.2 Winner-state reader map **[E]**

| State | Readers inside the group loop | Readers after the loop |
|---|---|---|
| Winner score | `search_into_impl` (running max, additive sum) | `select_menu_from_scored`, `extract_pool_evidence`, `extract_menu_evidence`, `pack_direct_into`, `entropy_pci_lexical`, `doc_winners_scores` (public, via `pool_features_into`) |
| Winner quality | `search_into_impl` (coverage delta) | `v3_set_coverage`, `v3_group_mask`, `v3_deliver_into`, `entropy_pci_coverage` |
| Winner kind | `search_into_impl` (replacement rules, literal guard) | `min_df_ratio` (tier-1 eligibility, all touched documents with 0 < cov < floor), `tier2_backfill`, `structural_score_one` (pool), `v3_build_pool`, `v3_deliver_into` |

**Finding.** Winner state is read after the loop by every document that passes eligibility (for kind, min-df) and by every pool or menu document (for score, quality, kind). It is not dead after the group that wrote it. The S1c and synthesis claim that score and quality are cold after accumulation holds only for the decision of the replacement itself, which is inside the loop.

### 1.3 Ordering dependence **[E]**

The touched list is in first-touch order (group-major, posting order). Every consumer that selects or truncates sorts first under the strict total order `(score desc, doc asc)` or `(tier, score desc, doc asc)`:

- Pool construction sorts `pool_cands` before `truncate(limit)` (`search_into_impl`, the sort at ~line 2757).
- `tier2_backfill` sorts its appended candidates before `truncate(start + slots)` (line 1698).
- The eligibility tier pass only writes per-document tiers (line 3258).

The only order-dependent output is the diagnostic `touched_coverage_into` (line 4496), which returns a vector in touched order. **Consequence [P]:** any traversal that changes touched order preserves the selected pool, the menu and the backfill exactly, provided every new selection also uses the total order. The diagnostic output must be reordered (sorted by document) or declared order-free.

### 1.4 Posting lists **[E]**

Each document contributes at most one entry per (term, list), because per-document term maps (`lpos`, keyed by term id) are emitted once per term, and documents are processed in ascending internal index. Lists are therefore sorted by document and contain at most one entry per document (`DensePosting { doc: u32, impact: f32 }`, 8 B per entry).

---

## 2. Measured inputs (census of the W1-H parent tree)

Census harness `w2_census` on the reference tree with the S1 work counters (`s1_counters`). 40 queries per width at 10K, 12 queries at 100K; queries drawn from corpus documents; `touched` = documents with a first touch in the query.

**Touched fraction and posting visits, 10K documents** (mean over queries):

| Regime | Width | Touched (fraction) | Posting visits | Visits per touched | Candidates |
|---|---:|---:|---:|---:|---:|
| moderate | 1 | 346 (3.5%) | 346 | 1.00 | 24 |
| moderate | 8 | 2,428 (24.3%) | 2,929 | 1.21 | 24 |
| moderate | 32 | 6,181 (61.8%) | 12,435 | 2.01 | 23 |
| ubiquitous | 1 | 6,654 (66.5%) | 6,654 | 1.00 | 24 |
| ubiquitous | 8 | 9,999.6 (100%) | 54,117 | 5.41 | 24 |
| ubiquitous | 32 | 10,000 (100%) | 211,596 | 21.16 | 24 |
| mixed | 1 | 1,732 (17.3%) | 1,732 | 1.00 | 17 |
| mixed | 8 | 8,722 (87.2%) | 18,883 | 2.17 | 24 |
| mixed | 32 | 9,723 (97.2%) | 67,663 | 6.96 | 23 |
| rare | 1 | 15 (0.15%) | 21 | 1.40 | 15 |
| rare | 8 | 111 (1.1%) | 171 | 1.54 | 24 |
| rare | 32 | 358 (3.6%) | 674 | 1.88 | 14 |

**100K mixed, width 8:** touched 83,717 (83.7%), posting visits 185,939, visits per touched 2.22, candidates 24.

**Index size and composition (live requested bytes):**

- 10K mixed: engine 31,678,843 B. Listed components 22.7 MB; unlisted residual 9.0 MB (28%).
- 100K mixed: engine 249,740,044 B. Listed components 186.9 MB; unlisted residual 62.8 MB (25%).
- At 100K the listed components are: lexical postings 24.2%, lexical document position-term lists 36.5%, lexical positions 27.4%, stem postings and position terms 5.7%, dictionaries 2.1%, temporal records 2.1%, all others under 2%.
- Cross-check: the FOB Expedition 0 record gives index retained 249.84 MB at 100K mixed; this tree gives 249.74 MB. The two agree to 0.04% **[E]**.

**Query-scoped winner state at 100K (allocated, exact layouts):**

- R0 fixed-width compact: 5 × 32 × 100,000 = 16.0 MB.
- W1-H at width 8: 5 × 8 × 100,000 = 4.0 MB (high-water; score 3.2 MB, ordinal 0.8 MB).
- Per-document scalars (lexical, coverage, stamps, tiers and similar): about 43 B per document, 4.3 MB at 100K **[E]** (W1 workspace accounting).

---

## 3. O2: can persistent winner scores be eliminated by exact reconstruction?

### 3.1 Distinguish persistent from temporary state **[P]**

By §1.1, a winner `(d, g)` is written and read only during group `g`'s loop. A **group-local hot array** of length N (one slot per document, reset per group through the touched list) holds exactly the values the loop needs:

- score (f32), quality (f32), ordinal (u8): 9 B per document;
- a per-document folded minimum winner df for tier-1 eligibility (u32, 4 B per document), updated at each group end. The fold `min` is order-independent, and O-MDF-1 verified exactness of the min-df fold against `min_df_ratio` (shadow zero mismatches; the fold was rejected as an optimization, not as arithmetic).

Hot state total: **13 B per document, independent of query width.**

After the loop, the persistent requirements are (a) the folded min-df for every touched document (for eligibility), and (b) the full winner row for the **survivors**, the documents that enter the pool or menu. Survivors are small: 24 per query in the census.

### 3.2 Reconstruction lemma **[P]**

Let `d` be a survivor. Define the replay of `d`'s winner row by iterating groups `g = 0 … G−1` in order; within a group iterate expansions `k` in stored order; for each `(k, g)` look up `d` in the posting list for expansion `k` (at most one entry, §1.4) and apply the production update rule: for a non-additive expansion, write when `cand > prev` with `cand = impact·q` (strict); for an additive expansion, `score += cand` and `quality += q`.

Claim: the replayed row equals the row produced by the production loop, bit for bit. Premise: the production loop applies the same operations to the same `(d, g, k)` sequence, and the rule depends only on `(d, g)` state and the posting's `impact`. §3.1 and §1.1 establish both premises. The additive path is the only accumulation whose order matters; the replay keeps `k` order, which is the order the loop uses.

### 3.3 Exceptional values and ties **[P]**

- NaN candidates never satisfy `cand > prev`, so they never replace; the replay makes the same comparison and reproduces the same state.
- Signed zeros compare equal under `>`; the first position wins, as in the loop.
- Equal impacts: the first expansion in `k` order keeps the winner. The replay visits `k` in the same order, so the same expansion wins.
- Infinite additive contributions propagate identically under the same operation order.

Verification obligation: bit-level comparison (`to_bits`) on all three cases, as the O1 and W1 tests already do for the production decode.

### 3.4 Score lifetime and the public borrowed-score contract **[E][P]**

| Stage | Score needed | Source of value under O2 |
|---|---|---|
| Accumulation (group `g`) | running max of `(d, g)` | group-local hot array |
| Eligibility (tier 1) | kinds only, via min-df fold | folded min-df per document |
| Structural scoring (pool) | kind and positional occurrence | replay of survivor |
| Menu selection, packing, evidence | score and quality of menu documents | replay of survivor |
| Public `pool_features_into` (borrowed `&[f32]`) | group strengths of each pool document | survivor row buffer, materialized after selection |

The public accessor `doc_winners_scores(scratch, internal_doc, group_count) -> &[f32]` returns a slice borrowed from scratch. Under O2 a non-survivor document has no stored row. Two options exist: (i) materialize all survivor rows into a workspace buffer and keep the borrowed slice for survivors only, which preserves the contract for every call the pipeline makes; (ii) change the signature to return an owned vector or `Option`. Option (i) preserves the API for valid calls; calls for non-survivors must be declared undefined, as the oversized-request case already is in W1 **[P]**.

### 3.5 Memory model **[P]**

Let `N` documents, `g` query width, `S` survivors.

- Persistent dense W1-H: `M_W1H(g) = 5·g·N`.
- O2 group-local: `M_O2 = 13·N + 5·g·S`.

Break-even: `13N < 5gN ⇔ g > 2.6`. **O2 saves winner memory only for width 3 and above, and loses at widths 1 and 2** (at width 1, `5N` vs `13N`). This is a negative result for narrow queries, and it is structural, not measurement noise.

At 100K mixed, width 8 **[P, using E]**: W1-H winner state 4.0 MB; O2 hot state 1.3 MB plus survivor rows 5·8·24 = 960 B. Saving 2.7 MB of winner state, which is **1.1% of engine live memory**. Including per-document scalars (4.3 MB, unchanged by O2) the query-scoped state falls from 8.3 MB to 5.6 MB, a 2.7 MB reduction, or 1.1% of engine live. The remaining query-scoped state is 2.2% of the total.

### 3.6 Computational cost of reconstruction **[P][Q]**

- Traversal work is unchanged: `V` posting visits, as in W1-H. O2 does not reduce accumulation work.
- Replay cost for `S` survivors, `g` groups and `L` expansions per group, with binary search over lists of mean length `d̄`: `S·g·L·log2(d̄)`. At 100K mixed, width 8: `d̄ ≈ V/g ≈ 23,242`, `log2 d̄ ≈ 14.5`, `L ≈ 1.3` **[E for V, d̄]**; replay ≈ 24 · 8 · 1.3 · 14.5 ≈ 3.6 k comparisons, about 2% of `V = 186 k`.
- With a sorted merge of survivor ids against each list (cursor sweep), replay is bounded by the list lengths already traversed, so the extra work is at most `V`.
- Hot-array reset per group: resetting only touched documents costs `g·t`, the same order as the current row reset (`g·t` writes). No extra cost.
- Min-df fold: one comparison per tier-1 candidate per group, no extra traversal.

**Conclusion [I]:** O2 changes memory, not computation. Its computational overhead is the replay (about 2% at 100K mixed width 8, predicted) and nothing else. The persistent-storage reduction does not by itself reduce total computation, and no time gain is predicted from O2 alone.

### 3.7 Whole-query historical fallback **[P]**

Additive expansions are per-`(d, g)` sums in `k` order (§3.2). The group-local hot array holds the additive sum, so additive groups do not require full-width historical storage. The historical fallback (full width, separate kind and quality arrays) is therefore not required for O2 on mathematical grounds. It remains the reference path until the additive replay is verified by digest. Recommendation: keep the fallback as the reference and remove it only after the O2 additive arm passes, which is a verification contract, not a result.

### 3.8 Determination **[I]**

- **Mathematically exact:** yes, under the lemmas in §3.1–3.3, with the verification obligations stated.
- **Physically worthwhile:** only for width at least 3, and only as a memory reduction of about 1–2% of engine live at 100K. Its real value is as the enabler of windowing (§4), where the hot array becomes block-bounded.
- **Compatible with observation requirements:** yes, if the borrowed-score contract is restricted to survivors (§3.4).

---

## 4. W2 (spatial sparsity) and windowing (temporal sparsity)

### 4.1 Dense versus touched-only storage for winner state **[P]**

Let `t = f·N` be the touched count. Persistent costs:

- dense (W1-H, width `g`): `5gN`;
- touched-only with a document-to-slot map: `4N` (map) `+ 5g·t` (slots); the touched list (4 B per touched document) exists in both designs and is excluded from both.

Crossover: `4N + 5gfN < 5gN ⇔ f* = 1 − 4/(5g)`. Values: `f* = 0.20` at width 1, `0.90` at width 8, `0.975` at width 32.

Hot-state variant (touched-only over the O2 hot array): `4N + 13fN < 13N ⇔ f* = 1 − 4/13 = 0.69`, independent of width.

The map cannot be avoided without a second per-document structure. The existing per-document generation stamp (`doc_stamp`, 4 B per document) is already allocated, but it holds an epoch, not a slot index, so the map is an additional 4 B per document **[E]**.

### 4.2 Crossover against the measured densities **[P][E]**

Using the census touched fractions (§2) and the W1-H state at width `g`:

| Regime, width | `f` | Dense W1-H winner state `5gN` (MB) | Touched-only persistent `4N + 5g·fN` (MB) | Touched-only hot `4N + 13fN` (MB) | Dense hot `13N` (MB) | Smaller persistent winner state |
|---|---:|---:|---:|---:|---:|---|
| rare, 8 | 0.011 | 0.40 | 0.04 | 0.04 | 0.13 | touched-only (saves 0.36 MB) |
| moderate, 8 | 0.243 | 0.40 | 0.14 | 0.07 | 0.13 | touched-only (saves 0.26 MB) |
| mixed, 8 | 0.872 | 0.40 | 0.39 | 0.15 | 0.13 | touched-only by 3% (near crossover) |
| ubiquitous, 8 | 1.000 | 0.40 | 0.44 | 0.17 | 0.13 | dense (touched-only costs 10% more) |
| moderate, 32 | 0.618 | 1.60 | 1.03 | 0.20 | 0.13 | touched-only (saves 0.57 MB) |
| mixed, 32 | 0.972 | 1.60 | 1.60 | 0.27 | 0.13 | equal |

**Finding [P]:** touched-only storage wins only where `f` is below the width-dependent threshold. At 10K the largest saving is 0.57 MB (moderate, width 32). For the hot variant the touched-only design beats the dense hot array (0.13 MB at 10K) only for moderate and rare densities; at mixed width 8 (0.15 MB) and ubiquitous it is larger. The dense hot array is already small in absolute terms. At 100K mixed, width 8 (`f = 0.837`, measured): touched-only persistent 3.75 MB against dense 4.0 MB, a 6% saving. A 100K rare-regime run was not measured; scaling the 10K rare density would give a saving of about 3.5 MB, which is a projection, not a result.

### 4.3 Windowing: exact block-local execution **[P]**

Partition documents into contiguous blocks of `W` internal indices. For each block, traverse each query posting list with a monotone cursor restricted to the block's document range; each list is read once in total (§3.6). Within a block, run the production group loop over block-local state (hot arrays of length `W`).

**Exactness [P].** The per-document update sequence is unchanged: for each `(d, g)` the same `(k, posting)` order applies (§3.2). Per-document scalars are updated in group order, as before. Global inputs are computed before traversal: group weights, rarity and document-frequency statistics come from the query's group construction, not from traversal (`build_acq_groups`, `g_rarities`, `g_rnorm`). Pool selection and tier-2 backfill are selections under the strict total order, so they can be computed from streamed block results (§4.4).

**Bounded state [P].** Block-local state is `(13 + 43)·W` bytes (hot state and per-document scalars for the block) plus global state: the retained eligible inventory `12·E` (if retained) and the streamed top-`K'` heap `8·S` (candidate records). With lazy inventory the `12E` term is removed.

**Size of the bound.** At `W = 2,048`, `g = 8`: block state 58 · 2,048 = 118.8 KB; retained inventory at 100K mixed `12 · 11,683 = 140.2 KB`; heap 8 · 24 = 192 B. Total ≈ 0.26 MB against 8.3 MB for W1-H at 100K **[P, using E]**.

**Crossover with W1-H [P].** W1-H total query state `(5g + 43)N`; windowed `58W + 12E + 8S`. Windowing is smaller when `N > (58W + 12E + 8S)/(5g + 43)`. At `g = 8`, `W = 2,048`: `N > 1.4 k + 0.14 E`. For the measured regimes, windowing reduces query state beyond about 2–3 thousand documents.

### 4.4 Cross-window selection and tier-2 backfill **[P]**

- **Continuous admission (V3-A, V3-AB):** the pool is the top `K_A` of the admitted set by `(score desc, doc asc)`. A streaming top-`K_A` heap over block results is exact because the order is total (the O-SEL-1 theorem; the synthesis audit §4 verifies the global-top-k identity for disjoint windows). The heap holds `K_A` records, so its state is independent of `N`.
- **Tiered admission (V3-B) and tier-2 backfill:** backfill admits `bound − k1` tier-2 candidates, where `k1` is the **global** count of tier-1 candidates. A naive windowed run needs `k1` before selecting tier-2, which would force a second traversal. The exact alternative: keep a streaming top-`bound` heap of tier-2 candidates during the single pass, where `bound` is known in advance (it is `min(slot_cap, k_target)`, a query-level constant). At the end, truncate to `bound − k1` **[P]**. Because the tier-2 sort key is total, the truncated prefix equals the naive result. This avoids a second pass. Verification obligation: digest parity on Tiered arms.

### 4.5 Released state and what must remain global **[P]**

| State | Lifetime under windowing | Why |
|---|---|---|
| Block hot arrays (score, quality, ordinal) | released at block end | read only within the block's group loops |
| Per-document scalars (lexical, coverage) | released at block end, except for documents in the heap | read by pool construction for heap candidates |
| Min-df per document | released at block end; tier-1 decision made in-block | eligibility reads only this document's kinds |
| Heap records (candidate scores, ids, tiers) | global, size `K'` | selection state |
| Survivor winner rows (for structural, menu, evidence) | materialized for heap members at window end, or replayed after selection | §3.2 replay |
| Eligible inventory (complete list for observation) | global if retained (`12E`), otherwise recomputed on request | observation contract |
| Touched-coverage diagnostic | per-document, needed only for diagnostics | §1.3: order-free after sorting |

### 4.6 Cost of windowing **[P][Q]**

- Posting reads: `V`, unchanged (monotone cursors).
- Cursor boundary checks: `(N/W)·L_q` where `L_q` is the number of query lists. At 100K, `W = 2,048`, width 8, `L_q ≈ 16`: 49 blocks × 16 ≈ 800 boundary checks against `V = 186 k`, about 0.4%.
- If cursors are re-seeked per block by binary search instead: `(N/W)·L_q·log2(d̄) ≈ 11 k` comparisons, about 6% of `V`.
- Global selection: the existing sort over `E` eligible candidates is already measured at 3.4% of 100K mixed acquisition (S1c). Windowed selection sorts each block's admitted candidates and merges, which costs the same order, `E·log(E/blocks)`.
- Cache locality: hot arrays of `58W` bytes fit in L1/L2 for `W ≤ 2,048` (119 KB), against the 4.0 MB W1-H array. Predicted benefit: fewer last-level-cache misses on winner updates. **[Q] unmeasured.**

### 4.7 W2 as a windowing alternative **[P][I]**

Windowing bounds state by `W` without a document-to-slot map, because block-local addressing is `d − d0`. Touched-only storage needs the 4 B map and an extra indirection per posting visit (one additional random read per visit, about `V` extra reads). Windowing dominates W2 on both memory and indirection. **W2 is therefore parked as an independent mechanism.** It remains a candidate only for a regime where neither windowing nor dense storage is adequate, which the measurements do not show.

---

## 5. Interaction and composition

### 5.1 Resource accounting across the three mechanisms **[P]**

Let `R` be retained state, `A` active state, `C_r` reconstruction work, `T` temporal exposure (memory × time). Per query:

- `R_W1H = (5g + 43)·N + I` (index `I`, dominant).
- `R_O2 = (13 + 43)·N + 5g·S + I` (hot state replaces persistent winner state).
- `R_win = (58·W + 12·E + 8·S) + I` (windowed, bounded).
- `A` is the working state at a given time: `A_W1H = (5g+43)·N`, `A_win = 58·W`.
- `C_r`: O2 adds replay `S·g·L·log d̄`; windowing adds boundary checks `(N/W)·L_q`.
- `T = ∫ live state dt`: for dense designs `T = (5g+43)·N·τ`, where `τ` is the traversal time. Windowing keeps each document's state alive for its block's duration, so the integral is comparable but the peak falls from `(5g+43)N` to `58W`. **The value of windowing is peak bounding, not total exposure.**

### 5.2 Pairwise composition **[P][I]**

| Pair | Relation | Reason |
|---|---|---|
| O2 × windowing | **complementary** | O2 makes block state a function of `W`; windowing makes the hot array bounded. Together: `13W` hot state, with replay for survivors. |
| O2 × W2 | **redundant** | O2's hot array is dense over the window; touched-only over a window adds a map to save at most `(1 − f)·13W`, which is small at the window scale. |
| W2 × windowing | **redundant / counterproductive** | Windowing already bounds state; W2 adds a map and per-visit indirection. |
| windowing × W1-H high-water | **subsumes** | Block state is `5g·W`; the high-water question moves to a fixed `W`. W1-E's reclaim gains little once `W` bounds state. |
| windowing × lazy inventory | **complementary** | The `12E` term is removed, so the bound becomes `58W + 8S`, independent of `E`. |
| windowing × tier-2 backfill | **conditionally complementary** | Exact only with the streamed top-`bound` heap (§4.4); a naive two-pass design doubles traversal. |
| O2 × fallback | **simplifying** | If the additive replay is verified, the historical fallback is removed; otherwise it stays. |

### 5.3 Observation constraints **[E][P]**

- Complete eligible inventory (`v3_inventory_into`): `12E` if retained, or recomputed on demand. It is a comprehensive observation, not retrieval state. Under windowing the recompute path costs one more traversal, paid only when requested. This is the one observation that re-introduces a global dependency; it must be declared in the contract.
- Touched-coverage diagnostic: needs per-document coverage; recompute per window or retain 4 B per touched document. Order-free after sorting (§1.3).
- Borrowed group strengths (`doc_winners_scores`): survivor-only under O2 (§3.4).

### 5.4 Where smaller representations raise the relative value of overhead **[P]**

When state falls, fixed and per-document costs dominate. At 100K mixed, width 8: winner state 4.0 MB, per-document scalars 4.3 MB, index 250 MB. Halving winner state saves 2.0 MB, 0.8% of live; halving scalars saves 2.2 MB, 0.9%. Metadata and allocator costs (the per-allocation overhead of 2–3 vectors per window) are not measured here and are expected to be small against 58W for W ≥ 512.

### 5.5 Unified model **[P]**

Engine live state at size `N`, query width `g`, touched fraction `f`, eligibles `E`, survivors `S`, window `W`:

`M(N) = I(N) + min{ (5g+43)N ; 58W + 12E + 8S ; … }` with the min selecting the representation, and
`I(N) ≈ 2.5 kB × N` at the measured mixed corpus (250 MB at 100K).

Winner-state share: `s_W1H = 5gN / (I + (5g+43)N)`. At 100K, `g = 8`: `s = 4.0 / 258 = 1.6%` (index 249.7 MB, W1-H query state 8.3 MB; the index share is 96.8%). **The representation frontier for query-scoped state is already below 2% of engine live memory at 100K. The remaining physical limit is the index.**

---

## 6. Experimental arms (design only; not executed)

| Arm | Mechanism | Authoritative? | Controls and defect instruments | Pre-registered observable |
|---|---|---|---|---|
| O2-A | group-local hot array + min-df fold + survivor replay | yes, if parity | replay in reversed `k` order (defect); min-df without recompute on replacement (defect); group reset omitted (defect) | digest parity vs W1-H on all SCALE populations and the width schedule; survivor row bit equality; state bytes |
| O2-B | additive replay without historical fallback | yes, if parity | additive order reversed (defect); fallback retained as reference | additive digest parity on the compound lifecycle fixture |
| WIN-A | block-local windows, monotone cursors, streaming top-K | yes, if parity | window boundary off by one (defect); cursor not reset per list (defect); block size `W ∈ {256, 2048, 16384}` | digest parity; peak state bytes; boundary-check count |
| WIN-B | Tiered with streamed top-`bound` backfill | yes, if parity | naive two-pass reference; backfill truncation defect | Tiered digest parity on the four 10K populations |
| W2-A | touched-only persistent storage | no (parked) | map omitted (defect); touched list order (defect) | state bytes vs census touched fractions only |
| MEAS-A | cost split by stage (posting read, winner update, min-df, structural) | diagnostic | per-stage counters | share of acquisition, not total time |

---

## 7. Verification contracts

1. **Bit equality** of replayed survivor rows and production rows (score, quality, ordinal), for every SCALE and width-schedule query and every non-survivor document that is later read.
2. **Digest parity** of the full public observation (candidate count, snapshot, packed identities, menu, pool features, inventory) for every arm against W1-H, with zero mismatches.
3. **Decoder sensitivity** for each new representation (defect controls as in W1, §3 of the closure).
4. **Total-order checks:** every selection and truncation point has a total-order key; the touched-order audit (§1.3) is repeated after any traversal change.
5. **Boundary checks:** windows at `d0 − 1`, `d0`, `d1 − 1`, `d1` for every block boundary, including the last document and last group.
6. **Refused and empty queries** interleaved with windowed queries, with a fresh-workspace comparison.
7. **Accounting:** initialized length, active span and allocated capacity reported separately, as in W1.
8. **Time:** not measured in this pass. Any timing claim follows the W1 classifier and a quiet-machine repeat.

---

## 8. External research (verified and labelled)

Verified bibliographic records (metadata only, from the publisher or index pages):

- **Broder, Carmel, Herscovici, Soffer, Zien (2003)**, "Efficient query evaluation using a two-level retrieval process", CIKM 2003, pp. 426–434, DOI 10.1145/956863.956944. Defines the WAND predicate and two-level evaluation with dynamic pruning. Some third-party summaries quote a "90% reduction" of full evaluations; that figure is **not verified against the paper** and is treated as unverified here.
- **Ding and Suel (2011)**, "Faster top-k document retrieval using block-max indexes", SIGIR 2011, pp. 993–1002, DOI 10.1145/2009916.2010048. Block-max index for early termination. Relevant here as a block-level bound structure; GENESIS has no such bound yet (pruning, Atlas rank 4, unproven).
- **Gustavson (1978)**, "Two fast algorithms for sparse matrices: multiplication and permuted transposition", ACM TOMS 4(3). The sparse accumulator (SPA) for row-wise accumulation is attributed to this line of work. The full 1978 text was not retrieved; the SPA's exact layout is **not verified** here. Analogy used: the touched list plus the dense accumulator is a SPA (§4.1).
- **Chen, Xu, Zhang, Guestrin (2016)**, "Training deep nets with sublinear memory cost", arXiv:1604.06174. Recomputation against retention: O(√n) memory for n layers at extra forward work, the same retention-versus-recomputation trade as replay (§3.6). An analogy: the domain differs, and the bound is for a chain of layers, not a posting traversal.

Established results used as mathematics (not cited as external claims): strict total orders make top-k composition exact over disjoint partitions (the window theorem, synthesis audit §4, verified); monotone cursors over sorted lists read each entry once; binary search costs `log2` comparisons.

Analogies, not results: sparse accumulators for sparse matrix products (touched-only storage); late materialization (replay); block-local tiling (windowing). Untested hypotheses: L2 residency of the 13 B-per-document hot state; the cost of per-visit indirection in W2.

---

## 9. Results against the research principles

- **Feasibility is not efficiency.** O2 and W2 are mathematically feasible; §3.5, §4.2 and §4.6 show that their memory savings are small against the index, and that W2 adds an indirection per visit.
- **Logical reduction is not measured reduction.** All state values above are layouts, not allocator measurements, except the W1 measurements already recorded.
- **Negative results.** O2 loses at widths 1 and 2. W2 loses above the crossover and for ubiquitous and wide-mixed workloads. Windowing's benefit is peak bounding, not total exposure.
- **Persistence is not cost.** O2 leaves computation unchanged; the replay adds about 2%.

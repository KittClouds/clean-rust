# GEN-V4-SCALE-S0-E: realization proofs (design only)

**Classification:** `DESIGN_ONLY`. No retrieval realization is implemented. Canonical source is unchanged. The S0 tree contains measurement-only accessors and counters (see the S0 diagnostic patch), which do not alter retrieval output (S0-C parity check).

**Evidence base:** S0-A (timing residual), S0-B (layouts, allocation, liveness), S0-C (work counts on R23, SCALE 10K mixed and ubiquitous), posting integrity audit. Artifacts are listed in the findings file. Statements below are labelled:

- **[M]** measured in S0,
- **[D]** derived by formula from measured constants,
- **[P]** proved here, restricted to the stated scope,
- **[O]** open proof obligation,
- **[A]** analytical assumption, not measured.

---

## 0. Source facts the proofs rely on

| Fact | Evidence |
|---|---|
| Winner state is `winners_score: f32`, `winners_qual: f32`, `winners_kind: WinnerKind`, each `n x MAX_GROUPS(32)`. | [M] source (`DenseScratch`, `with_capacity`); layout probe: `WinnerKind` = 8 B, align 4; total 16 B per slot. |
| Winner writes occur only in the posting-traversal loop of `search_into_impl`. Group-local reset is `fill` over `base..base+group_count`. | [M] liveness scan: winner write sites are on lines 1814-1816, 1832-1835 and 1876-1878 of the S0 tree before counters were added, i.e. after the fill at 1741-1743 in the same loop. |
| Winners are consumed after acquisition: `min_df_ratio` and entropy helpers (in `v3_build_pool`), `tier2_backfill`, `structural` scoring, `select_menu_from_scored`, `pack_direct_into`, `v3_deliver_into`, extraction and entropy diagnostics. | [M] liveness table. |
| Per-group expansion count is bounded by `MAX_EXPANSIONS = 10`. | [M] source constant. |
| Winner update rule: additive expansions sum into the slot; non-additive expansions replace the slot only on `cand_sc > prev_sc` (strict). Ties keep the first-seen winner. | [M] source lines 1822-1878 (S0 tree before counters). |
| Equal-impact ties (no update) occurred **0** times in R23, SCALE mixed and SCALE ubiquitous. | [M] S0-C. |
| Additive groups occurred **0** times in R23, SCALE mixed and SCALE ubiquitous. | [M] S0-C. The additive code path is therefore not exercised by these regimes. |
| Posting lists are strictly increasing in document id with no duplicates and no out-of-range ids, in every family and regime tested. | [M] posting integrity audit (lit lists 596 to 44,658 across regimes; 0 violations in any family). |

---

## 1. Storage: W0 to W3 (spatial and dimensional compression)

### 1.1 Models (formulas; evaluated in `V4_SCALE_S0_WINDOW_MEMORY_MODEL_V01.json`)

Per-document scalar state (outside winners): **35 B** per document [M], from the element sizes of `doc_stamp`, `lexical`, `cov_weight`, `doc_final_scores`, `doc_tier`, `cov_uniform`, `cov_visible`, `doc_prerank` and `v3_inventory`. Winner payload: **16 B per slot** [M].

| Arm | Formula | N = 100K | Fraction of W0 |
|---|---|---:|---:|
| W0 dense, capacity G | `N(35 + 16G)` | 54.7 MB [D, matches measured 54,721,256 B] | 1.00 |
| W1 dense, active width g_max = 28 | `N(35 + 16 g_max)` | 48.3 MB [D] | 0.88 |
| W2 touched-only, capacity G | `T(35 + 16G) + 4N + 4T` | 48.5 MB at R23 T/N = 0.874; 46.8 MB at mixed T/N = 0.843; 55.5 MB at ubiquitous T/N = 1.0 | 0.86 to 1.01 |
| W3 touched-only, active width | `T(35 + 16 g_max) + 4N + 4T` | not tabulated | below W2 |

### 1.2 Proof of the layout equivalence (order preservation) [P]

A dense-to-touched mapping `slot(d)` assigned at first touch is a bijection between touched documents and rows. Winner and document updates for a fixed document `d` occur in the same order (group, expansion, posting) in both layouts, because the loop nest is unchanged and only the row address differs. Therefore every floating-point operation sequence per document is identical, and the first-seen rule is unchanged. **Scope:** exact in value; memory is the only difference.

### 1.3 Assessment [D, M]

- Active width (W1) reduces storage only if the capacity is set to the workload maximum. At G = 32 the current code allocates 32 slots regardless of `g`, while the R23 active count ranges from 7 to 28 (mean 18.8) [M]. A capacity below 32 is a workload-dependent decision that must be validated against the supported query widths. Cap-128 and unsupported widths are excluded.
- Touched-only saves memory only when the maximum `T` is well below `N`. Measured `T/N` is 0.84 to 0.9998 [M]. In these regimes **W2 and W3 offer little or no saving**. The gain is bounded by roughly `1 - max(T/N)` and does not apply to the tested regimes. Sparse regimes (rare-term-dominated corpora at 1M documents) were not measured [O].
- The 35 B per-document scalar state is untouched by W0 to W3 except through the sparse mapping, so W0 to W3 cannot reduce it below `35N`.

---

## 2. Ordinal encoding (O1)

### 2.1 Representation

For each `(document, group)` slot store `ord ∈ {0..10}` (0 = unmatched, `k+1` = expansion `k`) and the winning score `s = f32(impact × q)` [M for the arithmetic]. Store qual and kind through a query-local **group table** `T[g][k] = (kind_k, q_k)` built from the group items.

Bytes per slot: **5** (`u8 + f32`) against 16 today [D]. At 100K documents and G = 32: 19.5 MB against 54.7 MB (**−64%**) [D]. The group table is `136 B` per group [M], i.e. 4.35 KB at G = 32, per query.

### 2.2 Reconstruction lemma [P, for non-additive groups]

Let a group `g` have no additive expansion (`additive` bit clear for all `k < cnt`). For any document `d`, let `slot = (d, g)` be written by the max rule at expansion `k*` (the last write). Then:

1. `winners_kind[slot] = kinds[k*]` and `winners_qual[slot] = quals[k*]`, both exactly (the max branch copies both; no arithmetic is applied to qual on that branch).
2. `winners_score[slot] = cand_sc` is stored as the f32 value. O1 keeps this value, so it is exact.
3. If no write occurred, `ord = 0` and the reconstructed kind is `None`, qual is `0.0`, score is `0.0`, which matches the reset state.

Therefore `(kind, qual, score)` is recovered exactly from `(ord, s)` and the group table. The lemma holds for the max path. It does **not** hold for additive slots, where `score` and `qual` accumulate sums of several contributions and no single ordinal determines them.

### 2.3 Fail-closed condition [P]

O1 is applied to a query only if the query has no group with an additive expansion. Otherwise the query uses the full representation. Measured additive group count in S0-C is 0 for all three regimes, so the fallback has not been exercised. The fallback must be tested before any implementation (see the proof obligations, §9).

### 2.4 Mixed groups [P]

A group can contain an additive expansion and a max expansion. In the source, a max write can overwrite a sum (`cand_sc > prev_sc`). If the final write is a max write, the reconstruction in §2.2 is valid. If any additive write occurs after the last max write, the slot holds a sum. Therefore the fail-closed rule applies to every group that contains an additive expansion, not only to all-additive groups.

### 2.5 Descriptor lifetime [O]

The group table must live until the last winner consumer: packing, delivery, entropy diagnostics and extraction (§0). It must be retained on the workspace, not in a local variable of `search_into_impl`. Its lifetime is the query lifetime. The table adds `136 B x g` per query and must be counted in the memory model (done as a term above).

### 2.6 Exceptional values [O]

Required before implementation: behaviour when `impact` or `q` is NaN, infinite, negative or subnormal; the source assumes finite values but this is not enforced in the proof. `cand_sc > prev_sc` is false for NaN, so a NaN candidate never becomes a winner; this must be checked against the reconstruction.

**Conclusion:** O1 is **proved for non-additive groups** at the level of exact reconstruction and fail-closed coverage. Its computational effect is unmeasured. It is the smallest independently attributable first step (§10).

---

## 3. Late materialization (O2)

O2 stores only the ordinal and recovers the score by a lookup `impact(d, k)` in the posting list of expansion `k`, followed by `f32(impact × q_k)`.

- Exactness [P]: the posting list is sorted and unique in document id (§0, integrity audit), so a binary search returns the unique entry for `d`. The product is the same f32 operation, so the result is bit-identical when the same operands are used.
- Missing entries [P]: if `d` is not in the list, the slot must be `ord = 0`. This holds only if the write path sets `ord` exactly when a posting is visited. Required proof [O].
- Cost [M/O]: lookups occur once per winner read per candidate. Their number is roughly `A × g` per query (from the S0-C counts: A is the admitted count, g the active groups). Their time cost is **not measured** in S0.
- O2 does not remove the need for `kind` and `qual`. Those still come from the group table, so O2 is only a further reduction of the 4-byte score, at a lookup cost.

**Status:** proved for the lookup equivalence under the sorted-unique lemma; cost unmeasured; not implemented.

---

## 4. GAM-Exact and GAM-SingleAdd

The current loop is already group-major: for each group, for each expansion, for each posting [M]. GAM-Exact would replace per-group winner state with a group-local buffer and keep the same per-document update sequence. Winner state of earlier groups must still persist, because structural scoring and packing read `winners_kind` for all groups [M, §liveness]. Therefore GAM-Exact alone does not reduce persistent winner state. Its memory benefit requires O1 or O2 for persistence.

GAM-SingleAdd replaces the update sequence with one final sum per group. It changes the floating-point operation sequence and is **excluded** from equivalence-preserving qualification.

---

## 5. Singleton specialization

### 5.1 Measured coverage [M]

| Regime | Singleton groups / groups | Singleton posting work / P |
|---|---:|---:|
| R23 | 436 / 1,111 = 0.392 | 0.747 |
| SCALE 10K mixed | 1,503 / 1,600 = 0.939 | 0.9998 |
| SCALE 10K ubiquitous | 1,600 / 1,600 = 1.000 | 1.000 |

Group-count and work-weighted fractions differ on R23 (0.39 against 0.75). Singleton dominance by work is much larger than by count.

### 5.2 Proof [P, under conditions]

For a singleton, non-additive group (`cnt = 1`) with a strictly increasing posting list, each document appears once. The first-touch reset sets the slot to `(0, 0, None)`. The update rule then gives:

- if `cand_sc > 0`: one write, `score = cand_sc`, `qual = q`, `kind = k`, `lexical += cand_sc`, `cov_weight += q × r_norm`. The coverage updates are equal to the general path, because `prev = 0` makes `cand_sc - prev_sc = cand_sc` and `(q - 0) × r = q × r` exactly;
- if `cand_sc ≤ 0`: no write, no lexical or coverage change. The fast path must keep this guard. Without it the result differs for zero impacts.

### 5.3 Not proved [O]

Exceptional values (NaN, negative impact), the `acq` branches that write `cov_uniform` and `cov_visible` with the same conditional, the `literal_first` `continue` rule, and the touched bookkeeping. The coverage fraction is measured; the cost saving is **not measured**. The singleton path does not remove first-touch resets. Do not describe it as computationally free.

---

## 6. Group-final minimum-df fold

`min_df_ratio` reads `winners_kind` for all groups after accumulation [M, `v3_build_pool`]. The slot for group `g` is written only inside group `g`'s loop [M]. Therefore its final value is known when group `g` completes. A fold at group completion can maintain a per-document running minimum of `df(winner)` over groups.

**[P]** The fold equals the post-hoc minimum over final winners, provided the fold consumes the final winner at group completion and uses the same integer minimum and the same sentinel for the no-winner case. Required conditions: unmatched-group handling, `f32` conversion and division by `N` unchanged, Tier-2 eligibility unchanged [O].

Storage: 4 bytes per document (`u32`), replacing the post-hoc read of `g` kinds [D]. No runtime implementation is authorized.

---

## 7. Bounded acquisition selection (Q0, Q1, Q2)

**Measured:** acquisition retention `A/E` is 1.0 on R23 (the cap does not bind), 0.119 on SCALE mixed and 0.023 on SCALE ubiquitous [M]. The cap therefore binds on the scale regimes, which is where selection cost matters.

**Proof [P, continuous and tiered orders].** The comparator (`score` descending by `total_cmp`, then document index ascending) is a strict total order on distinct document ids. For a strict total order, the first `K` elements of the sorted list equal the output of an exact partial selection followed by sorting of the `K` survivors (Q1), and equal the output of a bounded heap (Q2). Ties are resolved by document id, so no tie ambiguity arises among distinct documents.

**Required conditions [O]:**
- inventories smaller than `K_A` and equal to `K_A`;
- empty inventory;
- metadata computed across the full inventory before selection (`v3_inventory`, `doc_prerank`, `pre_cap_candidates` and `v3_smax` depend on the whole inventory);
- `v3_inventory` and any consumer that needs ranks beyond `K_A` require the full ranking. A bounded selector changes that output and needs a separate execution contract. The historical diagnostic must not be silently redefined.

**Not measured:** the share of acquisition time spent sorting. This is required before Q1/Q2 can be prioritised (§10).

---

## 8. Exhaustive hard-windowed traversal

### 8.1 Preconditions [M]

Posting lists are strictly increasing and unique in document id, for every family, on R23 (for `lit`, `alias`, `stem` and `compound`), SCALE mixed and SCALE ubiquitous. The `morph` family is empty in these configurations.

### 8.2 Per-document update order [P]

Windowed traversal partitions documents into windows. Processing window by window, with groups in the same order and postings in document order within each window, preserves the per-document sequence (group, expansion, posting). Therefore lexical, coverage and winner updates are identical per document.

### 8.3 Global dependencies [O]

- `rev_max` (temporal revision groups) is computed over the whole candidate pool before scoring. A windowed scan must complete it first, which requires a pre-pass or a two-stream design.
- `g_rarities`, `total_rarity`, `g_rnorm`, `v3_smax` and the group weights are computed before accumulation and are global. They are preserved if computed once before the first window.
- The Tier-2 conditional backfill (`tier2_backfill`) reads global state after traversal. The two-stream reduction using exact Tier-1 counts and bounded Tier-2 survivors is **not proved** here. Its conditional counters, including historical zero values when backfill is not invoked, must be preserved.

### 8.4 Not a block-skipping design [M]

This section does not introduce block skipping, block-max indexes or acquisition-level pruning. Those are excluded.

---

## 9. Window memory model

`M_window = M_document_state + M_winners + M_cursors + M_survivors + M_other`.

At W = 2,048 documents [D, evaluated in the window model file]:

| Representation | Winner payload | Total window model | Fits L2 per core (512 KiB), by model only |
|---|---:|---:|---|
| 16 B slots (current) | 1.05 MB | 1.13 MB | no |
| 5 B ordinal slots (O1) | 0.33 MB | 0.41 MB | yes by the model (408,416 B of 524,288 B). Postings streams and other data are not included, and residency is not measured. |

Cursor, survivor and other terms use assumed layouts [A]. Measured cache residency is **NOT_MEASURED**. No window size is selected. A 2,048-document window is not automatically L2-resident, and the L3 (96 MiB) is shared.

---

## 10. Proof obligations (open)

1. O1: exceptional values (NaN, infinite, negative, subnormal) in `impact` and `q`.
2. O1: mixed-group rule (§2.4) executed on a real corpus with additive groups present. No such regime is in S0.
3. O1: group-table lifetime through every winner consumer (§2.5), including diagnostics.
4. O2: missing-entry and zero-score states (§3).
5. Singleton: exceptional values and `literal_first` / acquisition branches (§5.3).
6. Min-df fold: sentinel and conversion equivalence (§6).
7. Q1/Q2: metadata across the full inventory and the separate execution contract for ranks beyond `K_A` (§7).
8. Windowed: the Tier-2 two-stream reduction and `rev_max` pre-pass (§8.3).
9. Lossless future index: no proof attempted in S0.

---

## 11. Accounting note on the index and the workspace

At 100K documents [M, FOB record, and S0 workspace measurement]: index retained 249.84 MB, workspace retained 54.72 MB, winner payload 51.20 MB. The winner payload is therefore **16.8 %** of total retained allocation (51.20 / 304.56) and **93.6 %** of the workspace. The index is **82.0 %** of total retained allocation. The S0 measurements concern the workspace. They do not address the index. Winner-state realization can shrink the per-query workspace from 54.7 MB to about 19.5 MB (O1, G = 32). It cannot reduce the 249.84 MB index.

This refines the resource statement. "Resource dominance" holds inside the workspace, where winner state dominates. It does not hold for total retained allocation, where the index dominates.

---

## 12. What this document does not establish

- Any latency or throughput benefit of O1, O2, GAM, singleton, Q1/Q2 or windowed traversal.
- That any mechanism is correct for additive groups, mixed groups or exceptional values.
- Hardware bottleneck attribution (cache or DRAM). The S0 hardware counters are `NOT_MEASURED`.
- Any qualification result. All mechanisms are `NOT TESTED` for qualification.

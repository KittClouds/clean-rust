# O-SEL-1 selection proof (V01)

**Scope:** exact bounded acquisition selection in `v3_build_pool`, for `V3Admission::Continuous` (primary) and `V3Admission::Tiered` (secondary).
**Code:** `src/osel.rs` (`continuous_cmp`, `tiered_cmp`, `select_exact_prefix`), applied in `src/direct_runtime.rs` (`v3_build_pool`, `v3_inventory_into`).

## 1. Comparators (historical, unchanged)

- Continuous: `C(a,b) = b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1))`.
- Tiered: `T(a,b) = tiers[a.1].cmp(&tiers[b.1]).then_with(|| b.0.total_cmp(&a.0)).then_with(|| a.1.cmp(&b.1))`.

Here `a.1` is the internal document index. The document identities in one eligible inventory are unique: the touched list is appended once per document per query (first touch only, guarded by `doc_stamp`), so no two distinct elements share an index.

## 2. Strict total order

**Lemma 1.** For both comparators, `Equal` holds only for identical elements.

*Proof.* `f32::total_cmp` is a total order on bit patterns: it returns `Equal` only when the bits are equal (so `-0.0` and `0.0` differ, and NaN has a fixed rank). Reversing the arguments keeps totality, and `then_with` composes lexicographic total orders. For the tiered branch, `tiers[..]` is an ordinary `u8` order. If `Equal` held for two distinct elements, the document index tie-break would require equal indices, which contradicts uniqueness. Hence the comparator is antisymmetric, transitive, and total on the eligible set. ∎

## 3. Prefix identity

Let `S` be the eligible multiset (each element unique under the order), `E = |S|`, `P = min(E, K_A)`, and `F` the historical full sort of `S` under the comparator.

**Lemma 2.** After `select_nth_unstable_by(P-1, cmp)` followed by `sort_unstable_by` on `[..P]`, the slice `[..P]` equals `F[..P]` element for element.

*Proof.* The standard-library contract for `select_nth_unstable_by(k)` guarantees that the element at index `k` is the one that would be there under a full sort, that elements before `k` compare less than or equal to it, and that elements after compare greater than or equal to it. With `k = P-1`, the first `P` positions hold a set `L` of the `P` smallest elements of `S`. Under Lemma 1 the set of the `P` smallest is unique, and its sorted order is unique. Sorting `L` under the same comparator therefore yields exactly the first `P` elements of `F`. The sort is not stable, but stability is irrelevant because no two elements compare equal. ∎

**Case P = E.** `select` is skipped; the whole slice is sorted. This is the historical full order.
**Case P = 0.** Nothing is selected and nothing is ordered.

## 4. Scores and tiers

The comparator reads only stored `f32` scores and the per-document tier. No score is recomputed and no arithmetic changes. Score bits are preserved because the elements are moved, not recomputed.

## 5. Downstream inputs are unchanged

**Lemma 3.** After the build, `pool_cands` equals `F[..min(P, structural_depth)]`, which is `F[..min(E, K_A, structural_depth)]`. The historical value was `truncate(depth)(truncate(K_A)(F))`, which is the same prefix.

Every consumer reads `pool_cands`, so every consumer receives the same input (see `O_SEL_1_CONSUMER_AUDIT_V01.json`).

**Lemma 4 (pre-ranks).** The prefix is sorted, so the pre-rank of the `i`-th prefix element is `i`, which equals its historical index in `F`. Pre-ranks are written only for prefix documents. Only scored documents (a subset of the prefix) are read.

## 6. Complete inventory on request

**Lemma 5.** `elig_cands` holds exactly the historical pre-sort eligible tuples (a permutation of `S`). `v3_inventory_into` clones it, sorts the clone under the same comparator and the same doc-tier state, and maps indices to external identifiers. By Lemma 1 the result equals `F` and therefore the historical `v3_inventory`.

**Tier state.** The tiered comparator reads `doc_tier`. `doc_tier` is written only in the scan of the same build, which also fills `elig_cands`. No other write occurs between a build and a later observation of that query (see the consumer audit), so the observed tiers are the tiers at build time.

## 7. What the proof does not cover

- It does not prove floating-point equality of scores beyond identity of stored bits; scores are not recomputed.
- It does not prove the scoring mathematics, the competitive certificate, or any evidence claim. Certificate digests are checked empirically (O_SEL_1_CERTIFICATE_PARITY_V01.json).
- The oracle tests and the parity runs are finite checks. The proof rests on the standard-library contract for `select_nth_unstable_by` and on Lemmas 1 to 5.

## 8. Empirical checks run

- Unit oracle (`src/osel.rs` tests): empty and zero cap, single and boundary sizes, ties across the boundary (both branches), signed zero, infinities and NaN, tier-dominates-score, 400 randomized trials with forced ties.
- Digest parity on 142,520 fields across all populations and both admission modes (O_SEL_1_PREFIX_PARITY_V01.json).

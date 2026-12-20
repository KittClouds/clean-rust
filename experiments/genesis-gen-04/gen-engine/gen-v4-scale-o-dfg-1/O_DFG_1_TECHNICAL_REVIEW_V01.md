# O-DFG-1 technical review (V01)

**Reviewer:** coding operator, at the owner's request ("review and lock"). Not a Scientist 1 disposition.
**Reviewed:** the O-DFG-1 proposal and the DFG-1B refinement from Scientist 2's concurrence.

## Checks performed

1. **Existential equivalence (Claim E).** `fl(usize->f32)` and `fl(x / n)` for positive `n` are monotone, so the minimum commutes with the rounding. The existential form is therefore exact for finite `theta_df`. Verified on 200,000 randomized cases with zero mismatches.
2. **Empty set.** With no non-None slot, the historical ratio is `INF`, and `INF <= theta` is false for every finite `theta`. The existential is false over an empty set, so the two agree. They disagree only when `theta = INF`, which is why the guard falls back.
3. **Threshold domain.** `theta_df` is validated to lie in [0, 1] (`acq_v01.rs`), so the guard is defensive only.
4. **Write-set lemma.** Confirmed by grep: the only non-None writes to `winners_kind` are `kinds[k]` in the group loop (lines 2477 and 2542), and the only other write is the `None` fill at first touch.
5. **NoneRare skipping.** A `NoneRare` group has no passing expansion. Any winner in it comes from its own expansions (check 4), so it cannot pass. Skipping it is exact.
6. **AllRare zero-lookup.** Every expansion passes, so any non-None winner passes. The slot must still be read for non-None; only `winner_df` and the division are skipped.
7. **Eligibility order.** The gate sits at the same point as the historical test, after the coverage-floor and positive-coverage checks, and before the visible-coverage test.

## Points the lock carries

- The gate's counters measure a different quantity from the historical `elig_mindf_calls`. The shadow must compare decisions, not call counts.
- The historical legacy tier-2 backfill (`direct_runtime.rs` line 1554) uses a different predicate form (`> theta`, with `usize::MAX` handled separately). It is not in the V3 eligibility path and is excluded from DFG.
- The defective control must be a real decision error, not a counter change.

## Open gate

Scientist 2 conditioned the OWNER:GO lock on Scientist 1 review of DFG-1B. This review is not that disposition. The lock is provisional until Scientist 1 reviews it.

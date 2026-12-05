# O-DFG-1 lock (V01): Exact Existential Rarity Gate

**Authority:** OWNER:GO issued by the owner ("review and lock").
**Parent:** O-SEL-1 (`research:run:genesis-v4-scale-o-sel-1:bounded-selection:20261201T235342Z`), the accepted experimental parent. O-MDF-1 is a rejected performance optimization and is not a parent.
**Technical review:** performed by the coding operator at the owner's request, recorded in `O_DFG_1_TECHNICAL_REVIEW_V01.md`. It is not a Scientist 1 disposition. Scientist 2 conditioned the lock on Scientist 1 review of the DFG-1B refinement; that review remains an open gate, so the lock is provisional on it.
**Canonical integration:** NOT AUTHORIZED. Research only. No promotion.

## 1. Question

Can the historical below-floor test `min_df_ratio(d) <= theta_df` be decided exactly as an existential test over the group slots, without computing the complete minimum, and does that save work?

## 2. Historical contract (preserved)

`R(d) = INF` if no slot of `d` is non-None, else `fl(fl(min_g df_g) / n)`, with `n = external_ids.len().max(1) as f32`. Eligibility: `!(R(d) <= theta_df)` rejects. Coverage floor, visible-coverage test, tier assignment, acquisition scores, eligibility order and counters keep their meaning; counters that count min-df calls change their meaning and are reported as such.

## 3. Exact existential form

Let `pass(e) = fl(fl(df(e)) / n) <= theta_df` for each expansion `e`. Let `W(d)` be the set of groups with non-None slot at `d`.

**Claim E.** For finite `theta_df` (validated to [0, 1]): `R(d) <= theta_df` iff there exists `g` with non-None slot `w[d,g]` and `pass(w[d,g])`.

*Proof.* `fl(x)` for usize-to-f32 conversion and `fl(·/n)` for positive `n` are monotone non-decreasing. Hence `fl(fl(min_g df_g)/n) = min_g fl(fl(df_g)/n)` (verified empirically on 200,000 randomized cases as well). Then `min_g a_g <= t` iff `exists g: a_g <= t`. For `W(d)` empty, `R = INF` and `INF <= theta` is false for every finite theta, matching the existential over an empty set. ∎

**Guard.** If `theta_df` is not finite (not reachable under validated configuration), fall back to the historical `min_df_ratio` path. This fails closed for the no-winner case, where `INF <= INF` would be true.

## 4. Query-level classification (DFG-1B)

Per query, per active group `g`, with `E_g` the expansions in `g_items[g].kinds[0..cnt]`:

- `AllRare(g)`: every `e` in `E_g` passes.
- `NoneRare(g)`: no `e` in `E_g` passes.
- `Mixed(g)`: otherwise.

Cost: at most `32 x 10` `winner_df` evaluations per query; zero per-document workspace.

**Gate (DFG-1B), per below-floor document with positive coverage:**
1. For each `AllRare` group in order: if the slot is non-None, accept (no `winner_df` lookup, no division).
2. For each `Mixed` group in order: if the slot is non-None and `pass(kind)`, accept.
3. Otherwise reject. If there are no `AllRare` and no `Mixed` groups, every such document is rejected in O(1) per document.
`NoneRare` groups are never read during eligibility.

**Exactness of DFG-1B** follows from Claim E and the write-set lemma: a `NoneRare` group contributes no witness, and an `AllRare` group's non-None winner always passes.

## 5. Write-set lemma (verified)

Every non-None value written to `winners_kind[base + g]` is `kinds[k]` for the group's own `g_items[g].kinds[0..cnt]`. Verified by audit: the only writes are `direct_runtime.rs` lines 2477 (additive, guarded by `None`) and 2542 (non-additive), both of `kinds[k]`; the only other write is `fill(WinnerKind::None)` at first touch. Additive and mixed groups therefore keep the historical retained-kind semantics.

## 6. Arms

| Arm | Description | Authoritative |
|---|---|---|
| DFG-0 | frozen O-SEL-1 parent, historical `min_df_ratio` | yes |
| DFG-S | shadow: for every touched document, computes the existential decision by DFG-1B and the historical boolean `R <= theta`, compares them | historical |
| DFG-1A | bare short-circuit: existential loop over all groups, early return on the first passing non-None winner, one `winner_df` per non-None slot | yes (when promoted to test) |
| DFG-1B | query-preclassified gate of section 4 | yes (when promoted to test) |
| Control | deliberately defective gate (classification uses `<` instead of `<=`, or treats `Mixed` as `AllRare`); the shadow must detect it | no |

Principal timing builds contain no shadow comparisons and no counters.

## 7. Required verification

- Zero shadow mismatches on boolean parity, on every touched document, all populations, both admission modes.
- Exact boundary tests: `df as f32 / n == theta_df` and neighbours at +/- 1 ULP of `theta_df`.
- Hand-built synthetic fixtures (Scientist 2 requirement): `AllRare`, `Mixed` and `NoneRare` queries; rare-to-common replacements; additive and mixed groups; both Continuous and Tiered admission; empty and OOV groups; no-winner documents.
- `cargo test --release` on the default build and explicitly on each feature-enabled build (DFG-S, DFG-1A, DFG-1B, control).
- Golden verification: 7,120 checked, zero mismatches.
- Digest parity (acquired inventory, scores, menu, packed identities, certificate) against DFG-0, including ordered menu identities.
- Physical accounting: slot reads, `winner_df` lookups and eligibility decisions per arm, reported separately from the O-MDF-1 counts.
- Timing: the rule pre-registered in `O_MDF_1_LOCK_V01.md`, reused unchanged. Three rotated process repeats with five sweeps, on 10K mixed (primary), 10K ubiquitous, moderate and rare (controls), and 100K mixed (preflight).
- Canonical identity 25 of 25 against the FOB pre-manifest, before and after.

## 8. Pre-registered expectations (recorded before execution)

- The gate removes `winner_df` lookups on rejected documents only where `AllRare` or `Mixed` groups exist with rejected slots. SCALE singleton groups are either `AllRare` or `NoneRare`, so the gate removes their `NoneRare` reads and never calls `winner_df` for them. Expected gain: largest on populations with many `NoneRare` singleton groups; zero where every group is `Mixed`.
- No outcome is assumed. A regression is reported with the same rule as before.

## 9. Exclusions

No promotion, no canonical integration, no per-winner df cache, no MDF-1 revival, no ordinal encoding, no singleton specialization, no windowing, no capacity 128, no Phase II. No access to original gate4, G0-T2 or protected populations.

## 10. Status

Lock recorded. Execution is not yet authorized: Scientist 2 conditioned the lock on Scientist 1 review of the DFG-1B refinement, and no OWNER:GO for execution is recorded.

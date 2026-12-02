# O-MDF-1 dispositions (V01)

**Decision record only. No promotion. Relayed by the owner from the Scientist 1 and Scientist 2 reviews.**

## Scientist 1

- Accept the group-final fold as mathematically exact and the shadow equivalence within its declared scope.
- Reject MDF-1 as an authoritative performance optimization. Preserve the negative findings and the feature-gated research implementation.
- Retain O-SEL-1 as the accepted experimental parent.
- Accept the retained-buffer capacity reconciliation. Preserve the open boundaries: full delivery payload and attachment byte digests, synthetic fixtures, feature-specific test targets, and the 7,200 assertion recount.
- Do not implement the proposed per-winner document-frequency cache automatically.
- Propose O-DFG-1 (Exact Existential Rarity Gate) as the next research investigation. Research proposal only.

## Scientist 2

- Concur with Scientist 1 on all points above.
- Endorse O-DFG-1 with a design refinement: query-level pre-classification of each active group as AllRare, Mixed or NoneRare, with a fail-closed guard for non-finite thresholds, an exhaustive write-set lemma, and hand-built fixture controls. Scientist 2 conditions the OWNER:GO lock on Scientist 1 review of this DFG-1B refinement.

## Owner decision

- Hold O-DFG-1 for Scientist 1 review of the DFG-1B refinement. No lock, no build, no promotion, no canonical integration.

## Pre-lock checks performed (read-only)

- Write-set audit: the only non-`None` writes to `winners_kind` in the group loop are `kinds[k]` from the group's own expansion list (`direct_runtime.rs` lines 2477 and 2542). The `fill(None)` at first touch is the only other write.
- Rounding check: `fl(min_g df_g / n) == min_g fl(df_g / n)` on 200,000 randomized cases (float32 rounding of a fixed positive divisor is monotone, so the minimum commutes). Zero mismatches.

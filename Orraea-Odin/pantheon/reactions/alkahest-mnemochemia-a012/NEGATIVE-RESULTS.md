# PANTHEON-ALKAHEST-a012 · MNEMOCHEMIA — Negative Results & Boundaries

1. **Initial native build had `1,511` transient cap violations (`exit 1`).**
   Demoting one active slot per decision tick on a `4×` cap drop (`65,536 → 16,384 B`) lagged behind the winter boundary; replaced with a hard synchronous winter clamp (`violations = 0`).
2. **Recipe-larger-than-plan counterexample (`CATALYTIC-RECIPE-ATLAS.csv`).**
   For small linear forms, a `32 B` recipe metadata envelope exceeds the `24 B` executable plan (`ratio = 0.75×`). Recipes earn rent only when substantially smaller than active execution state (e.g., `24 B` vs `256 B` = `10.66×`).
3. **Recipe-heap crowding during repeated winters (`FAMINE-MEMORY-RECOVERY.csv`).**
   Retaining `585` recipes (`14,040 B`) by Winter 3 left room for only `9` active catalysts inside the `16,384 B` famine cap — showing why recipes themselves must eventually compete for memory rent against active plans!
4. **Fingerprint collisions are real (`FINGERPRINT-COLLISIONS.csv`).**
   Matching `(n_terms, support_popcount)` does not certify equivalence; direct coefficient or truth-table verification remains mandatory.
5. **General Boolean affine equivalence is NOT claimed.**
   Level III blind discovery was demonstrated only on a restricted `n = 5` permutation family.

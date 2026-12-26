# PANTHEON-ALKAHEST-a017 · SYMBIOSIS — Mathematical Witness

1. **Exact Möbius inversion on `2^N` (`MOBIUS-WITNESSES.json`):**
   $$m(S) = \sum_{T \subseteq S} (-1)^{|S|-|T|} V(T)$$
   - **Pure third-order synergy:** `V(S) = 100` iff `S = {0,1,2}`, else `0` → `m(S) = 0` for all `|S| ≤ 2`, and `m({0,1,2}) = +100`.
   - **Pairwise synergy:** `m({0,1}) = +50` (singletons `0`).
   - **Redundancy (OR gate):** `m({0,1}) = -40` (singletons `+40`).
   - **Antagonism:** `m({0,1}) = -50` (singletons `+20`, pair `-10`).
   - **Context-dependent sign reversal:** interaction `V({0,1}|C) - V({0}|C) - V({1}|C) + V(C)` equals **`+30`** for `C = ∅` and **`-30`** for `C = {2}`.
2. **Executed 3-law rewrite BFS (`COMPLEX-CERTIFICATION.json`):**
   Start `(R1, X1, R2, X3)`, goal `(X26, R3)`: only `K = {L1, L2, L3}` succeeds (`10` expansions); every proper subset fails.

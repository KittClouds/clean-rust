# PANTHEON-ALKAHEST-a018 · MORPHOGENESIS — Mathematical Witness

1. **Sequential composition contract:**
   For `L_i = (P_i, τ_i, Q_i, W_i)`: `P_12(x) = P_1(x) ∧ P_2(τ_1(x))` and `τ_12 = τ_2 ∘ τ_1`.
2. **Misleading structural compatibility witness:**
   `P_1(x) = (x & 1 == 1)`, `τ_1(x) = x ⊕ 3`, `P_2(y) = ((y>>1)&1 == 1) ∧ (y&1 == 1)`.
   Abstractly `L_1` produces bit `1` needed by `L_2`, yet concretely `P_1(x) ∧ P_2(τ_1(x))` is **false on all `8/8` inputs**.
3. **Backward-chaining scaling (`STRUCTURAL-FAMILIES.csv`, `HIGHER-ORDER-RECOVERY.csv`):**
   - Python: `120` families (orders `2, 3, 4, 6, 8`) solved in **`672`** total expansions vs **`141,648`** exhaustive subsets (**`210.8×`** fewer).
   - Native Odin: order-`32` complex inside a `4,096`-law population solved in **`32`** expansions (vs `2^32 - 1`).
4. **Causal intervention (`CAUSAL-INTERVENTION.csv`):**
   Removing any `L_0..L_3` from a unique 4-chain yields `NECESSARY`; adding `ALT_0_2` reclassifies removing `L_0` as `ALTERNATIVE_VALID`; removing distractor `D_0` yields `REDUNDANT`.

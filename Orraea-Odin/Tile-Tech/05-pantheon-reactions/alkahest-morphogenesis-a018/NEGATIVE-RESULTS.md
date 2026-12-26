# PANTHEON-ALKAHEST-a018 · MORPHOGENESIS — Negative Results & Boundaries

1. **Abstract prerequisite compatibility does NOT certify concrete applicability.**
   In the `G01` counterexample, `L_1` and `L_2` match abstractly on bit `1`, yet `P_12(x)` fails on `8/8` inputs because `τ_1` clobbers bit `0`.
2. **Bounded search failure does NOT prove mathematical impossibility.**
   Cyclic dependencies (`1 ↔ 2`) terminate cleanly as unresolved within the step budget (`exps ≤ 16`).
3. **Scope boundary.**
   Native `backward_chain_native` operates on acyclic bitmask prerequisite/effect graphs (`u64`); unrestricted nonlinear hypergraph synthesis and higher-degree Boolean expansion are NOT claimed.

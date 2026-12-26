# NOESIS-Ω-v2 · First-Class Negative & Unresolved Results

1. **NOESIS-E vs Explicit-Graph BFS (G19):** On `128` ProsQA DAGs (`N=24`), Shadow-Free NOESIS-E takes **`10.19 ms`** vs Adaptive BFS **`32.5 us`** and Bitset BFS **`19.9 us`** (`512x` slower than Bitset BFS!). On `N=48`: `222.6 us` vs `0.5 us`; on `N=64`: `1,004 us` vs `1.0 us`. NOESIS-E establishes *correctness & depth parity*, NOT raw CPU superiority on explicit graphs.
2. **Factor-of-2 Raw-Dot Overlap (N01):** At `w=1, W-W_c=10`, raw-dot predicate `16*1>10` passes while certified interval `8*1>10` fails (`L_act=384 < U_inact=640`).
3. **Naive Flat Omitted Counter (N03):** Violates soundness **`29/2,800`** times and reports `1` vs true `65,536` on depth-16 binary diamond chain.
4. **Sham Random Dimensional Growth (N06):** Expanding to `dim=5` with random rows stays obstructed (`sham_still_obstr=true`, `100/200` chance accuracy).
5. **Erased-Distinction Affine Fiber (Ω02):** `x_a=1451`, `x_b=1453` share `z=3` with kernel witness `v=6` (`fiber_dim=10`). Correctly stays **`UNRESOLVED`** — never fabricates missing coordinate values.
6. **Absent standalone donor dirs:** `prisma` maps to `prism/`; `chiasma` and `autogenesis` are not standalone dirs under `Orraea-Odin/` and are NOT claimed as imported native code.

# `SYMBIOGENESIS-a002` — Pre-Committed Predictions (Written Before Execution)

- **Parent run (untouched):** `symbiogenesis-a001` (`research:run:ginger-kitsune-odin-lab-v01:symbiogenesis-a001:7daf3a9df0553126eb98`, `082-symbiogenesis`).
- **Goal:** Push every `a001` prediction to crisp scoped verification — specifically resolving **`P3` (`PARTIAL`)**, **`P8` (`INCONCLUSIVE`)**, the **`ASYNC` sweep-order confound**, the **`H5` wrap-around port symmetry defect**, the **`H2_BINARY_ADD` multi-cell lagger**, and testing **error-gated edge pruning (`ADAPTIVE_PRUNE_G`)** starting from `EXPANDER`.
- **Zero-cheating boundary:** Exact histogram `LUT4` projection (`vote1 >= vote0`), Cayley local port indexing, and error-gated edge pruning operate strictly on observed training episodes with zero task IDs, zero test/future leakage, zero floats, zero gradients, and zero hardcoded task solutions.

## Pre-Committed Predictions (Refined Scope)

1. **P1 (Scoped):** On scalar `H0_PARITY`, `MONOLITHIC` matches or beats multi-cell tissues at `0` msgB; on cross-cell tasks (`H1_DELAYED_PARITY`, `H5_COMP_BOOLEAN`, `H3_REVERSAL`), intact communication beats `INDEPENDENT`.
2. **P2 (Scoped):** Cayley-ported `RING` solves `H5_COMP_BOOLEAN` at **`~100%` exact sequence extrapolation** (`N=8, 16, 32, 64`) when shortcut edges are absent; `EXPANDER`/`HYPERCUBE` outperform `RING` on diameter-limited exchange (`H4_UNBIASED_SORT`).
3. **P3 (Lift `PARTIAL → SUPPORTED (SCOPED)`):** With exact histogram-`LUT` projection equalizing optimization power between `SHARED` and `DIFF`:
   - On **homogeneous** local laws (`H5_COMP_BOOLEAN`, `H4_BOUNDED_SORT`), `SHARED` (`8 B`) matches `DIFF` (`8×N B`) with **`8×–64×` executable-law compression**.
   - On **heterogeneous** multi-role pipelines (`H7_ROLE_PIPELINE`: cell `0` parity → cell `1` copy → cell `2` invert, `H1_DELAYED_PARITY`), `DIFF` (`8×N B`) **decisively beats** `SHARED` (`8 B`).
4. **P4 (Sharpened):** Unconstrained random `ADAPTIVE_G` adds message overhead and hurts accuracy, whereas **error-gated `ADAPTIVE_PRUNE_G`** starting from `EXPANDER` cuts `MsgB` and lifts `H5_COMP_BOOLEAN` accuracy toward `RING` by pruning non-local diluting edges.
5. **P5 (Scoped):** Plain cellular recurrence still forgets Rule A on `H6_CHANGING_RULE` (`Ret_A << P1_A`).
6. **P6 (Scoped):** Approximate laws exhibit large `bit_acc >> exact_seq_acc` gaps; exact learned laws collapse that gap to `0.00 pp`.
7. **P7 (Scoped):** `EARLY_STOP` saves passes/msgs/ops losslessly on converged states.
8. **P8 (Lift `INCONCLUSIVE → SUPPORTED`):** Once intact `COMM` reaches high accuracy (`>90%` bit / exact on `H5_COMP_BOOLEAN` and `H7_ROLE_PIPELINE`), **`SHUFFLED_COMM` and `DELAYED_COMM`** cause massive accuracy collapse (>> `20 pp` drop on bit and exact sequence accuracy).
9. **P9 (New — `ASYNC` Confound Test):** Compare `SYNC`, `ASYNC_FWD` (`0..N-1`), `ASYNC_REV` (`N-1..0`), and `ASYNC_SHUF` (random permutation) at equal `MsgB` and `PrimOps` on `H4_BOUNDED_SORT` (`GRID`, `N=8`). If `ASYNC_FWD >> ASYNC_REV`, the `a001` jump was sweep-order alignment; if `ASYNC_SHUF >> SYNC`, multi-hop Gauss-Seidel propagation contributes independently of order.
10. **P10 (New — Lagger Lift):** Exact output-lane histogram `LUT` projection lifts `H2_BINARY_ADD` multi-cell `N=8` (and `MONOLITHIC`) substantially over `a001` (`52.9% / 0.39%`), achieving strong `len 5 → 20` exact sequence extrapolation.

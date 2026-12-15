# Frozen Experimental Design (`sbp-07-pathways-of-influence-v01`)

**Freeze Status:** Locked BEFORE running Stages A–D.

## 1. Independent Exact Verification & Seeding
- **Exact Finite References (`Stage 0A`, `Stage A`, `Stage C1/C2/C5`):** Exhaustive deterministic enumeration with dual independent analyzers (Moore partition refinement & pairwise witness BFS) + `float64` perturbation/Jacobian finite-difference tolerance `atol = 1e-10` scaled cleanly.
- **`DEV_CAL_FAM` (`[3601, 3602, 3603]`):** Used exclusively for selecting strongest deployable simple comparators (`Stage B` direct routing / `Stage C` orthogonal vs sparse gate) and calibration checks.
- **`EVAL_PRIMARY_FAM` (`[3701, 3802, 3903, 4004, 4105] x 24 = 120` paired episodes/cell):** Fresh Haar-orthogonal & skewed topological/trajectory generator families, zero outcome-triggered expansion, immutable paired exogenous traces.

## 2. Core Experimental Matrix Bounds
- **Stage B Core Topology Matrix (`B1`–`B4`):** Bounded subset across `{Chain, Tree, Diamond, Barbell}` covering path lengths `{1, 2, 4, 8}` (chains/trees) and cut widths `{1, 2, 4}` (diamonds/barbells), recording any topology-intrinsic coupling confounds explicitly.
- **Stage C Horizon Matrix (`C3`):** Exact `T in {1, 10, 100, 500}` across `{independent, correlated, persistent_bias, alternating, noop, target_switch}`.
- **Stage D Conditional Gate:** Executes **strictly conditional** on passing `0A` (`epoch=2` saturation fix + independent version/invalidation trace verification).

## 3. Acceptance Gates
- **Exact Reference Gate:** `0` deterministic contract violations, exact dual-analyzer & chromatic bound agreement, `0` silent stale commitments under known invalidation, `0` forbidden oracle accesses, `0` unaccounted side channels.
- **Selective Propagation Gate:** Candidate mechanism achieves `>= 20%` lower protected leakage vs strongest `DEV`-selected deployable simple baseline under matched budgets & public info, with target error `<= +0.02` and commitment coverage `>= -0.02` (or predeclared absolute tolerance when baseline leakage is `0.0`).

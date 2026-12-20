# Capability Report (`sbp-02r-robust-selective-change-v01`)

**Scope:** Exploratory capability characterization on fresh synthetic DEV worlds under CPU-only `float64` execution (`Qualification: HOLD`).

1. **Exact Local Geometry & Robust Constraint Solver (`Stage B`):**
   - When `eta <= 0.08` and keys remain well-separated (`r_norm > 0`), Lorentz-cone Euclidean SOCP enforces **`0.0000`** worst-case bound violations (`known_bound_public` and `calibrated_online` across 120 DEV episodes each).
   - Beyond moderate noise (`sigma >= 0.10` or `rho = 0.95` at `tau=0.25, ell=0.22`), worst-case ball intersections force **`100%` abstention** (`coverage = 0.0`), leaving `R02_ordinary_ridge` undefeated on average joint metrics (`0/6` passed joint candidate gate).
2. **Capacity-Bounded Retention (`Stage A` & `C2-04`):**
   - Strictly budget-compliant dense (`1,024 B`: `0.6504` vs compliant `992 B` hybrid `0.5046`), compressed hybrid (`2,048 B`: `0.8083` vs dense `0.6558`, sparse `0.6000`), and repaired sparse LRU (`4,096 B` & `8,192 B`: `1.0000`).
3. **Temporal Trajectory Selectivity (`Stage C`):**
   - Selective history anchoring with explicit supersession retraction (`A4`, `3,840 B`) reduces protected drift over `T=100` updates by **`41.0%`** (`0.1773 -> 0.1046`) without degrading recent legitimate updates (`0.1430` vs `0.1395`), outperforming blind reset (`0.5491` target error) and EMA (`0.9294` target error).
   - Flush-on-eviction cuts stale dense resurrection error from **`1.6752` down to `0.5602`**.

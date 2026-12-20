# Metric Contract (`SBP-05`)

Preserves independent multidimensional measurements across Content, Identity, Authority, Anchoring, Allocation, and Resources (never collapsed into one universal integrity score; zero-coverage conditional risk explicitly `None`).

## Prospective Workload Primary Outcomes & Practical Allocation Gate (`Section 13`)
1. **Deterministic Safety Floor:** `0` unauthorized stale returns in satisfied contracts, `0` persistent cap breaches, `0` peak working cap breaches, `0` hidden-info accesses, `0` rollback authority violations.
2. **Prospective Primary Metric (Selected Before Eval):**
   - On stationary/nonstationary retrieval workloads: **Cumulative task-specific loss `L_T`** (combines weighted miss error `+0.5`, stale error `+3.0`, invalid mutation `+2.0`, migration latency/op cost, controller overhead, with exact constituent breakdown!).
   - On authority/coverage regimes: **Valid-current coverage** (and separate `stale_return_rate` + `omission_rate`).
3. **Engineering Comparison Threshold (`Stage C` vs Strongest Fixed Deployable Baseline):**
   - `>= 10%` reduction in preregistered cumulative task loss `L_T` (OR `>= +0.05` valid-current coverage where chosen as primary), paired 95% episode CI strictly favorable, at equal persistent & peak caps, `<= 0.02` regression on identity/protected/stationary coverage (`noninferiority <= 0.02`).

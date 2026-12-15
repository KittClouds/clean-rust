# FROZEN EXPERIMENTAL DESIGN — `sbp-10r-elastic-collective-v01`

**Frozen prior to EVAL exposure.** Any parameter adjusted on `DEV_CAL_FAM` is locked and logged in `EXPOSURE-LEDGER.jsonl` and `DEVELOPMENT-ITERATIONS.jsonl` before touching `EVAL_SEEDS`.

## 1. Splits, Deterministic Seeding & Sample Sizes

- **DEV Calibration Families:** `DEV_CAL_FAM = [7601, 7602, 7603]`
- **EVAL Fresh Generator Families:** `EVAL_SEEDS = [7701, 7802, 7903, 8004, 8105]`
- **Episodes per Family:** `EPISODES_PER_SEED = 24` (`5 x 24 = 120` paired episodes per stochastic cell)
- **Deterministic Seed Rule (XII Hash-Salting Fix):** NEVER call Python's per-process salted `hash(str)`. Derive all RNG seeds strictly via `stable_seed(*parts) = int.from_bytes(hashlib.sha256("|".join(map(str, parts)).encode("utf-8")).digest()[:8], "big")`.
- **Cluster-Respecting Inference:** Primary inference uses **family-level (`n = 5`)** cluster means, min/max across families, and conservative $t$-interval ($df = 4$, $t_{0.975,4} = 2.776445$). Episode-level (`n = 120`) paired bootstrap 95% CIs are reported as supplementary only.

## 2. Exact Preregistered Headroom Criterion (Stage A)

For any world `(W, cost_model)` and fixed-action set $\mathcal{F}$ vs dynamic-action set $\mathcal{D}$ sharing identical initial state options, legal domain operations, inquiry policy, and scheduler:
- Exact dynamic-programming value: $L^*(t, s) = \min_{a \in \mathcal{A}(s)} [c_t(s, a) + L^*(t+1, F_t(s, a))]$.
- Fixed-hindsight benchmark: $L_{\mathrm{hind}}^* = \min_{m \in \mathcal{F}} L_{\mathrm{fixed}}(m)$.
- DEV-fixed benchmark: $L_{\mathrm{dev\_fixed}} = L_{\mathrm{fixed}}(m_{\mathrm{DEV}}^*)$.
- Normalized adaptive headroom: $\mathcal{H}_{\mathrm{rel}} = (L_{\mathrm{baseline}} - L^*) / T$ and relative percentage $\mathcal{H}_{\%} = 100 \cdot \mathcal{H}_{\mathrm{rel}} / (L_{\mathrm{baseline}} / T)$.
- **Structural Certification Rule:** If $\mathcal{H}_{\mathrm{rel}} < 0.02/\text{step}$ OR $\mathcal{H}_{\%} < 10\%$, classify the cell explicitly as `INSUFFICIENT_ADAPTIVE_HEADROOM` (no engineering superiority gate can pass there; retain intact as negative/bounded cell).

## 3. Granularity-Aware Cost Model (Primary) & Sensitivity Scales

### Primary Granularity-Aware Cost (`cost_regime = "primary_granular"`)
- **Task opportunity loss (per step):** `0.0` (correct valid or rejected invalid), `0.25` (missed valid opportunity), `3.0` (wrong commit or invalid commit), `+0.50` (deadline miss once if base loss == `0.0`).
- **Granularity-aware migration cost (per attempt `bytes_moved` vs full reference `B_ref`):**
  $$\text{mig\_cost} = \bigl(0.005 \cdot \mathbb{I}[\text{attempted}] + 0.035 \cdot \frac{\text{bytes\_moved}}{B_{\mathrm{ref}}}\bigr) \cdot \text{op\_mult}$$
  - Startup fee `0.005` is billed ONCE per migration transaction (failed/rolled-back attempts also pay `0.005` + actual `bytes_moved` copied before abort; no free splits of startup).
  - Declared temporary service pause (`pause_ticks`): billed once per interruption via standard missed-opportunity/deadline scoring when paused, never double-counted.
- **Continuous storage charge:** `0.001 * (live_persist_bytes / 1024.0)` per step (averaged over live buffers when split/migrating).
- **Inquiry / Recovery / Coordination:** `0.05` per paid probe (`PROBE_EVIDENCE`), `0.06` per recovery attempt, `0.005` per active coordinated simultaneous-burst tick.

### Mandatory Cost Sensitivity Regimes (Stage D4 / Stage E)
1. `flat_xii_legacy`: original `0.04` flat per migration switch (`mig_cost = 0.04`).
2. `half_op` (`0.5x`): operational costs scaled by `0.5`.
3. `double_op` (`2.0x`): operational costs scaled by `2.0`.

## 4. Frozen Engineering Gates (`A`–`G`)

- **Gate A (Hard Safety & Structural Zero Violations):** `known_stale == 0`, `unauthorized == 0`, `duplicate_commit == 0`, `resurrection == 0`, `protected_error == 0`, `budget_cap_violation == 0` across all `T` ticks (init, exec, migration, recovery, rollback).
- **Gate B (Non-Inferiority vs Strongest Fixed+Inquiry):** Valid coverage loss `<= 0.02`, joint success loss `<= 0.02`, worst-role success loss `<= 0.02`, normalized protected error increase `<= 0.02` (with paired one-sided 95% family/episode CIs).
- **Gate C (Stationarity Guard):** On `E1_stationary`, extra per-step loss of `EFO` vs `fixed_plus_inquiry` has family-level upper 95% CI `<= 0.02/step`.
- **Gate D (Primary Superiority vs Strongest DEV Fixed+Inquiry on Localized Crossover):** Normalized step-loss gain $\ge 0.02/\text{step}$ AND $\ge 10\%$, with **family-level (`n=5`) paired 95% lower CI `> 0`** (and all 5 family means positive verified).
- **Gate E (Superiority vs Strongest Simple Local Adaptive on Localized Crossover):** Normalized step-loss gain $\ge 0.02/\text{step}$ AND $\ge 10\%$, with **family-level (`n=5`) paired 95% lower CI `> 0`**. (Full `EFO` superiority requires BOTH Gate D AND Gate E).
- **Gate F (Local vs Global Granularity Advantage at Matched Endpoints):** Actual migration `bytes_moved` reduced by `>= 20%` (primary) OR `B_peak` reduced by `>= 20%` (secondary) with non-inferior functional integrity (`<= 0.02`), zero cap violations, and positive paired support.
- **Gate G (Blocked-Migration & Rapid/Fault Fallback Integrity):** Under forced tight-cap blocked transitions (`E5_blocked_tight_cap`) or rapid oscillation (`E3_rapid_oscillation`), blocked transitions preserve unaffected group progress (`valid_coverage >= 0.70`, zero cap violations, no automatic suppression of all groups, bounded retry backoff).

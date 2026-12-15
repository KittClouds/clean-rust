# FROZEN-EXPERIMENTAL-DESIGN · FIREFLY XII (`SBP-10`)

**Frozen Prior to Stage B–F Evaluation Execution**

## 1. Hypotheses (`XII-R1` .. `XII-R7`)

- **`XII-R1` (Conservation of functional distinctions):** Safe reorganization preserves distinctions needed for required future operations; compressed lost distinctions cannot be deterministically restored by expanding capacity alone without retained recovery state or new public evidence.
- **`XII-R2` (Collective instability):** Individually stable modes (`rho=0.5`) can diverge under alternating switching (`rho(BA) ≈ 1.4571`), delayed feedback, or coupling unless constrained by dwell-time/gain/viability invariants.
- **`XII-R3` (Collective resource regulation):** Explicit scheduling, token coordination, or pressure regulation alters collision, starvation, deadlines, and worst-role integrity relative to naive contention/deferral or blind priority; higher aggregate utilization does not imply higher functional utility.
- **`XII-R4` (Organizational economy):** Adaptive mode switching improves outcomes only when regime advantage and expected dwell exceed complete construction, telemetry, migration, temporary overlap, warmup, retirement, communication, and recovery costs.
- **`XII-R5` (Adaptive dependency grouping):** Dynamically regrouping factor replication (`k_j in {1, 2, 4, 8}`, `Var(N) = p(1-p) sum k_j^2`) under legitimate public fault/pressure evidence trades memory footprint against failure tail risk more favorably than locked extremes in transitional risk regimes.
- **`XII-R6` (Adaptive diagnosis):** Organizational transitions and external public evidence inquiry solve orthogonal failures; a `2x2` `{Fixed, Adaptive Org} x {No Inquiry, Charged Public Probe}` factorial separates information deficits (including XI's conflict cliff) from structural/allocation deficits.
- **`XII-R7` (Integrated collective regulation):** `CCOR` (`Capability-Constrained Organizational Regulation`) may outperform strongest `DEV`-selected fixed and simple adaptive comparators on **Family 2 (Slow Organizational Crossover)** while staying within `<= +0.02` noninferiority guard on **Family 1 (Stationary)** and cleanly diagnosing/reporting failure boundaries on **Family 3 (Rapid Conflict/Fault)** and **Optional Family 4 (Infeasible Migration)**; null outcomes are accepted without gate revision.

## 2. Seed Contract & Cluster-Respecting Statistics

- **`DEV_CAL_FAM`:** `[6601, 6602, 6603]` (locked exclusively for parameter/threshold/mode calibration).
- **`EVAL_PRIMARY_FAM`:** `[6701, 6802, 6903, 7004, 7105]` (`5` independent generator families x `24` paired episodes/family = `120` paired episodes per stochastic cell).
- **Cluster Accounting:** Report both family-level means/CIs (`n=5` families, acknowledging wide uncertainty across `5` independent clusters) AND paired `120`-episode CIs; never treat dependent steps inside a single `T=500` trajectory as independent samples.

## 3. Preregistered Nonnegative Loss (`6C`) & Gates (`6A`–`6H`)

- **Task Loss per Opportunity:** `correct_valid = 0.0`, `wrong_commit = 3.0`, `missed_valid = 0.25`, `invalid_reject = 0.0`, `unknown_defer_when_evidence_absent = 0.0`, `deadline_miss_once = 0.50` (counted once, never double-counted).
- **Declared Operational Costs (Normalized per Step):** migration state transform/copy `c_mig = 0.04/switch`, charged public inquiry `c_inq = 0.05/probe`, coordination msg/overhead `c_coord = 0.005/step`, storage pressure `0.001 * (bytes/1024)/step`, recovery restore `c_rec = 0.06/restore`. **Sensitivity Weights:** evaluated also at `0.5x` and `2.0x` operational cost weights.
- **Primary Stage F Gate (`6D` & `6E`):** Predeclared on **Family 2 (Slow Crossover, `T=500`)**: `>= 10%` reduction in mean cumulative loss AND `>= 0.02` absolute reduction in normalized per-step loss vs BOTH strongest `DEV`-selected fixed comparator AND strongest simple adaptive comparator (with equivalent public inquiry access), paired `95% CI_low > 0`, `<= 0.02` regressions on valid coverage, joint/worst-role success, and protected error, and `0` deterministic known-stale/unauthorized/duplicate/resurrection/cap violations.
- **Stationary Guard (`6F`):** On **Family 1 (Stationary)**, `CCOR` extra normalized loss per step must be `<= +0.02` vs strongest fixed comparator.

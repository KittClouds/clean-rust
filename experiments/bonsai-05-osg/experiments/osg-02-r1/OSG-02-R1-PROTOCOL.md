# BONSAI-05 · OSG-02-R1 PROTOCOL (SEALED)
**Experiment ID:** `OSG-02-R1` — *Empirical Reliability Regimes, Partial Identification & Verification Planning*
**Program:** `BONSAI-05` / Operational State Fabric
**Parent Frozen Binding:** `OSG-02` (`OSG-02-CLOSEOUT-MANIFEST.json` SHA-256: `59cc5e8a2c5b717ef60c3916f12397f7da60dfd27f86b00d4e617e76c6aa96f9`)
**Status:** LOCKED PRIOR TO PHASE `R1-B` AND SEALED EVALUATION

---

## 1. Scientific Mandate & Immutable Boundaries

`OSG-02` permanently froze with `02-A` PASS (`G1`–`G4`), `02-B` MIXED (`G6`–`G8` PASS, **`G5 = FAIL`** with `100%` stationary false-alarm inflation under IPW weights, `ND-OSG02-01`), and `02-C` CONDITIONAL (`Neon = VERIFIED_ARCHIVED_DEV`, `Frizz/WITNESS = NOT_DEMONSTRATED`).

`OSG-02-R1` investigates five strictly separated statistical and operational mechanisms on **fresh stream/world seeds (`80_000..89_999`)** without reopening authenticated-state systems research or modifying any ancestor file:
- **Workstream A:** Statistically calibrated sequential change detection (`< 10%` stream-level FWER across ALL `K = 3` contexts) + simple EWMA forgetting baseline + explicit Two-Stage Regime Management (`Stable -> Suspected -> Confirmed`, preserving historical regime records).
- **Workstream B:** Stratum-weighted Manski partial-identification bounds with finite-sample simultaneous confidence bands (Imbens–Manski style) under combined selection bias and MNAR missing verification.
- **Workstream C:** Fallible-verifier misclassification correction (Rogan–Gladen) with explicit Youden's `J_LCB <= 0.20` weak-discrimination abstention floor and correlated provider-verifier failure control.
- **Workstream D:** Audit allocation policies including post-confirmation throttling and regime-aware auditing, testing BOTH cost control AND recovery detection after throttling, under equal-budget and complete frontier views.
- **Workstream E:** Intermediate-risk (`p_conflict in [0.20, 0.40]`) & cold-start verification planning AND **end-to-end closed-loop online PRG -> Planner evaluation** where `Suspected` tightens reserves and triggers confirmation audits without discarding history, reporting BOTH gross planning utility and net closed-loop utility minus actual audit expenditure.

### Hard Execution Boundaries
- Zero edits to `OSG-00`, `OSG-01`, `OSG-02`, `NEON-STANDALONE`, `phoenix-native`, or `experiments/phoenix-qps-revc`.
- All opened `OSG-02` evaluation streams (`71_000..75_999`) are permanently retired; `OSG-02-R1` uses fresh disjoint seeds (`dev: 40_000..49_999`, `eval: 80_000..89_999`).
- Preserve `ND-OSG00-01..05`, `ND-OSG01-01..06`, and `ND-OSG02-01..07`.
- Zero live neural execution, zero weight modifications, zero Frizz/WITNESS protected access (`WTNS-008-QUAL-v01.1` untouched), zero external signing authority, zero automatic `R2`. Stop cleanly at `OSG-02-R1` closeout.

---

## 2. Four Pre-Seal Statistical & Operational Refinements (Locked)

1. **Stream-Level FWER `< 10%` Across All `K = 3` Contexts + Simple EWMA Forgetting Baseline (Workstream A):**
   - Calibrate per-context sequential thresholds for stream-level family-wise error rate (`P(>= 1 false alarm in ANY of K=3 contexts over T=250) < 10.0%`) on **`n = 60` dev threshold-selection streams** (`40_000..40_059`) and validate strictly on **`n = 120` held-out stationary dev validation streams** (`41_000..41_119`, requiring empirical FWER `< 10.0%` AND Clopper–Pearson exact 95% UCB `< 12.0%` BEFORE sealing!).
   - Include `A_EWMA` (fixed-half-life exponentially discounted hierarchical estimator, `half_life = 20` effective obs, zero change alarms) as a first-class baseline alongside `A0`–`A6`.
   - Include a **Context-Mixture Shift (Simpson's Paradox)** control (`LongNoisy` shifts `20% -> 80%` at `t = 100` with constant context-specific accuracy) ensuring mixture shifts are NOT mistaken for provider degradation.
2. **Stratum-Weighted Manski Bounds + Finite-Sample Simultaneous Confidence Bands (Workstream B):**
   - Under combined selective verification (`pi_i = 1.0` on conflicts vs `p_audit = 0.15` on untriggered) and MNAR missingness, compute stratum-specific availability `v_hat_s` and verified-positive rates `p1_hat_s` within each selection stratum, recombine via exact observed stratum weights `f_s`, and widen `[L_hat, U_hat]` by finite-sample simultaneous standard error bands `c_alpha = 1.96`:
     `L_ci = max(0, L_hat - 1.96 * SE_L)`, `U_ci = min(1, U_hat + 1.96 * SE_U)`.
3. **Explicit Weak-Discrimination Abstention Floor for Rogan–Gladen (Workstream C):**
   - Compute Youden's index `J = Se + Sp - 1` and its lower 95% confidence bound `J_LCB = J_hat - 1.96 * SE_J`. Whenever `J_LCB <= 0.20`, output `Unidentifiable` rather than clipping unstable estimates to `[0, 1]`.
   - Retain a correlated provider-verifier failure control (`corr = 0.60`, shared computational mechanism) where conditional independence fails and Rogan–Gladen degrades honestly.
4. **Operational Role for `Suspected` Regime State & Explicit Net Audit Accounting (Workstream E):**
   - In Condition 2 (closed-loop online `PRG -> Planner`), `Suspected` temporarily tightens verification reserves and schedules confirmation audits WITHOUT discarding historical statistics; regime branching/reset occurs strictly on `Confirmed`.
   - Report BOTH gross planning utility and net closed-loop utility (`Gross - 0.1 * AuditCost`) across Cold-Start (`0..30`), Steady-State (`30..70`), Post-Drift (`70..120`), and Combined (`0..120`) windows.

---

## 3. Registered Acceptance Gates (`G0`–`G8`)

| Gate | Scope | Pre-Committed Pass Criterion |
|---|---|---|
| **`G0`** | Parent integrity, reconciliation & `n = 120` stationary dev calibration | Frozen `OSG-02/01/00/NEON` intact, `PHOENIX_DIFF_COUNT = 0`, threshold receipt sealed, `n = 120` dev stationary FWER `< 10.0%` & 95% UCB `< 12.0%` on `A3`, `A4`, `A5`, `0` sealed eval opened pre-seal |
| **`G1`** | Sealed stationary FWER `< 10%` (`n = 100`/stratum) | Empirical stream-level FWER `< 10.0%` across `StableHomogeneous`, `StableHeterogeneous`, AND `ContextMixtureShift_Simpson` for `A3`, `A4`, `A5` (plus `LongHorizonStable_T500` robustness reported honestly) |
| **`G2`** | Degradation & recovery performance vs static & EWMA | `A4`/`A5` beat static `A1` on `Abrupt`, `Gradual`, `ProviderRecovery`, and `RepeatedDegAndRecovery` with `<= 0.015` MAE regression on `StableHeterogeneous`, AND explicitly quantify comparison against `A_EWMA` (preserving honest parity/loss where EWMA wins!) |
| **`G3`** | Stratum-weighted Manski partial-identification coverage | Empirical 95% finite-sample identification interval coverage `>= 90%` across ALL `5` missingness regimes (including `CombinedSelectionBiasAndMNAR`), dramatically outperforming naive unweighted Manski and biased IPW point estimates |
| **`G4`** | Fallible-verifier Rogan–Gladen correction & abstention floor | Under identifiable conditions (`SymmetricKnown`, `AsymmetricEstimated`), Rogan–Gladen reduces MAE `>= 50%` vs naive verifier-as-truth; under `WeakDiscrimination` (`J_LCB <= 0.20`), abstains as `Unidentifiable` (`>= 95%`); `CorrelatedFailure` preserved as unidentifiable control |
| **`G5`** | Audit allocation & recovery after throttling | `PostConfirmationThrottling` & `RegimeAwareAuditing` achieve `>= 90%` miscalibration detection AND `>= 85%` post-throttle recovery recognition while reducing total audit cost vs frozen `RiskDirectedWithFloor` |
| **`G6`** | Intermediate-risk (`0.20..0.40`) & cold-start planning | `UncertaintyAware_AdaptiveReserve` beats `Plain_AndOrPath` and `FixedReserve` on combined utility across Low/Intermediate/High/ColdStart/PartialID worlds and reduces gap to `ExactOPub` relative to frozen `OSG-02` `AdaptiveReserve` |
| **`G7`** | End-to-end closed-loop empirical `PRG -> Planner` | `ClosedLoop_TwoStageRegime_PRG` beats `ClosedLoop_StaticAndOr` and `ClosedLoop_FixedReserve` on **NET closed-loop utility** (after subtracting actual audit expenditure, paired bootstrap 95% CI > 0) and beats or matches `ClosedLoop_ImmediateReset_PRG` on steady-state stability |
| **`G8`** | Replay, authority, publication & parent preservation | `100%` deterministic replay of regime state history, `0` historical regime overwrites, `0` unauthorized transitions, `0` drift in commitment manifest, frozen parents 100% intact |

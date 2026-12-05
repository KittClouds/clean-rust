# BONSAI-05 · OSG-02 NEGATIVE-DATA & BOUNDARY LEDGER
**Experiment ID:** `OSG-02` — *Authenticated Operational State, Empirical Provider Reliability & Verification-Aware Acquisition*
**Parent Frozen Binding:** `OSG-01` (`f0f340a2aa38a0abf71d9331d100b1a2bbd8223d1af4893f07928cece488d0a7`)
**Historical Preserved Entries:** `ND-OSG00-01..05` and `ND-OSG01-01..06` remain intact and unmodified.

Every negative result, gate failure, unidentifiability boundary, and trade-off observed on the sealed `OSG-02` evaluation suite is recorded here without post-seal retuning.

---

## `ND-OSG02-01` — Gate `G5` Failure: Uncalibrated Page-Hinkley False-Alarm Inflation Under IPW Weights (`100%` False Alarms on `Stable`)
- **Observation:** On the `30` sealed eval `Stable` streams (`T = 200`, `ShortClean = 0.92`, `LongNoisy = 0.62`, `RareEdge = 0.85`), our pre-committed `HierarchicalDriftAware` detector (`delta = 0.04`, `lambda = 1.60`, `w_det = min(w, 2.0)`) triggered at least one false alarm on **`30/30` (`100.0%`)** stationary streams, violating the registered `<= 15%` false-alarm bound and causing **`G5 = FAIL`**.
- **Consequences Observed:** False resets degraded stationary accuracy (`Stable` MAE worsened from `0.0864` in static `HierarchicalShrinkage` to `0.1060` in `HierarchicalDriftAware`; Brier `0.1619 -> 0.1672`; `RareContext` MAE `0.0754 -> 0.0958`; `ProviderRevision` MAE `0.0729 -> 0.1036`), even while the same detector improved `AbruptDegradation` (`0.1571 -> 0.1184`, delay `2.9` steps), `GradualDegradation` (`0.1425 -> 0.1162`), and `ProviderRecovery` (`0.1599 -> 0.1253`, recovery delay `19.1` steps).
- **Root Cause & Next Design Requirement:** Under importance-weighted selective auditing (`w_i = 1 / pi_i = 4.0`, capped at `2.0`), individual audited errors inject variance-amplified residuals (`+1.16` per single Bernoulli error on a `0.62` cell), crossing an unweighted threshold `lambda = 1.60` within 2 random errors. A valid IPW-aware changepoint detector MUST normalize residuals by the Hajek linearized standard error (or use an `n_eff`-normalized sequential probability ratio / CUSUM threshold) calibrated strictly on development stationary streams before sealing. **Left unretuned to preserve pre-seal integrity (`0` commitment drift).**

## `ND-OSG02-02` — Unidentifiable MNAR Verification-Dependent Missingness (`+0.0942` Irreducible Bias)
- **Observation:** On the `30`-stream MNAR control (`60%` of incorrect assertions have unavailable verification), `NormalizedIPW` suffers **`+0.0942` systematic upward bias** (`MAE = 0.0942` vs `0.0164` under MCAR/full availability).
- **Scientific Implication:** Randomized auditing with positive inclusion probabilities (`pi_i > 0`) eliminates *selection* bias when labels are obtainable, NOT *verification-dependent missingness* (MNAR). When verification is systematically unavailable on hard/erroneous items, population reliability is formally unidentifiable without auxiliary bounds or Manski-style worst-case interval reporting.

## `ND-OSG02-03` — Fallible Verifier (`P7`, `92%`) Calibration Attenuation (`-0.0505` Bias)
- **Observation:** Replacing sound fixture verifier `P8` (`100%`) with fallible verifier `P7` (`92%`) in the `30`-stream selection-bias benchmark induces **`-0.0505` systematic bias** (`MAE = 0.0525`), pulling estimated reliability toward `0.50` (`R_obs = 0.92 * R + 0.08 * (1 - R)`).
- **Scientific Implication:** Empirical PRG calibration using fallible verifiers requires Rogan-Gladen / Dawid-Skene misclassification correction or explicit verifier-error bounds; noisy verifiers cannot be treated as noiseless ground truth.

## `ND-OSG02-04` — Cryptographically Signed Falsehoods Prove Authentication != Semantic Truth (`32/32` False Closures)
- **Observation:** In the `ForgedIndependenceCryptographicallySigned` adversarial stratum (`32` eval worlds), valid BLAKE3 keyed-MAC signatures verified `100.0%` (`32/32`) of forged false assertions, yet Arm `F` suffered **`32/32` (`100%`)** false closures absent a mandatory `P8` proof rule (matching `32/32` on `SilentUncontestedFalsehood` and `32/32` on `ForgedIndependenceUnauthenticated`, total `96/128` = `75.0%` overall across the 4 adversarial strata; `0/32` on `MandatorySoundProofBoundary_P8`).
- **Scientific Implication:** Cryptographic signatures establish attribution and byte integrity, never factual correctness.

## `ND-OSG02-05` — Merkle Batched-Update Overhead Under Dispersed & `100%` Cascades (`N = 262,144`)
- **Observation:** At `N = 262,144`:
  - On `25%` **dispersed** updates (`65,536` leaves), `Batched` performed `262,143` hash ops (`65.20 ms`) — **`2.0x` more hash ops and `2.2x` slower than `25%` clustered** (`131,073` ops, `29.41 ms`), though still faster than `FullRebuild` (`99.43 ms`) and `4.3x` faster than `PerLeaf` (`280.30 ms`).
  - On `100%` cascades (`262,144` leaves), `FullRebuild` (`92.61–105.16 ms`) consistently beat `Batched` (`110.44–133.82 ms`) because deduplication/sorting overhead adds cost when every internal node is touched anyway.
  - On `50%`-semantically-shielded cascades (`N = 65,536`, `50%` fraction), **`D_s = 32,768` != `D_m = 16,384` != `D_c = 49,152`** — commitment leaf work exceeded semantic change work by **`3.0x`** because retracted justification records still mutated their authenticated state leaves even when alternative justifications shielded downstream propositions!

## `ND-OSG02-06` — `RiskDirectedWithFloor` Higher Audit Cost Without MAE Advantage Over `UniformRandom` on Stationary Miscalibration
- **Observation:** In the `30`-stream silent-miscalibration audit benchmark (`G6`), `UniformRandom` (`p = 0.15`), `StratifiedProviderContext`, and `RiskDirectedWithFloor` all achieved **`100.0%`** miscalibration detection and nearly identical population MAE (`0.0603`, `0.0622`, `0.0635` vs `ConflictOnly = 0.6577`, `NoAudit = 0.2923`). However, `RiskDirectedWithFloor` spent **more** audit budget (`mean_audit_cost = 640.5`, `40.0` audits/stream) than `UniformRandom` (`541.9`, `33.9` audits/stream) because its `0.30` high-discrepancy boost stayed active while discrepancy remained `> 10 pp`!
- **Scientific Implication:** Once miscalibration is confirmed (`|R_hat - R_decl| > 0.10` with sufficient `n_eff`), a risk-directed auditor should *throttle down* to the exploration floor rather than continuously oversampling an already-flagged miscalibrated provider.

## `ND-OSG02-07` — `Frizz` & `WITNESS` Real-Brick Adapters Remain `NOT_DEMONSTRATED`
- **Observation:** While all three archived `NEON-STANDALONE` developmental outputs (`F01_MultiEnt_B20`, `D2_DetRel_PureCues_Abstain`, `LFM3-Frozen V2-B`) passed read-only schema-mapping checks (`VERIFIED_ARCHIVED_DEV`), `Frizz_State3_Proposals` and `WITNESS_State4_State5_Envelopes` remain strictly **`NOT_DEMONSTRATED`** (`WTNS-008-QUAL-v01.1` untouched).

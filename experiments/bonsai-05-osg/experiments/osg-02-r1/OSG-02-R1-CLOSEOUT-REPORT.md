# BONSAI-05 · OSG-02-R1 CLOSEOUT REPORT
**Experiment ID:** `OSG-02-R1` — *Empirical Reliability Regimes, Partial Identification & Verification Planning*
**Program:** `BONSAI-05` / Operational State Fabric
**Parent Frozen Binding:** `OSG-02` (`OSG-02-CLOSEOUT-MANIFEST.json` SHA-256: `59cc5e8a2c5b717ef60c3916f12397f7da60dfd27f86b00d4e617e76c6aa96f9`)
**Pre-Eval Commitment Manifest SHA-256:** `01bb52c78a1e7d8d3b7c3b5660327ac8aa2a71b4844883c243ce263d075f9782` (`0` post-seal drift)

---

## 1. Independent Workstream Dispositions & Gate Verdicts (`G0`–`G8`)

All `9` pre-committed gates were evaluated on fresh sealed streams/worlds (`seeds 80_000..88_999`, zero reuse of retired `OSG-02` streams, zero post-seal retuning):
- **Workstream A (Sequential Reliability & Regimes):** **`MIXED`** (`G0` & **`G1` PASS** — `< 10%` FWER achieved across `K = 3` contexts and Simpson mixture shifts! **`G2` FAIL** — `A_EWMA` dominated continuous estimation across every dynamic regime, and `A5` confirmation delay slightly trailed static `A1` on recovery!)
- **Workstream B (Stratum-Weighted Partial Identification):** **`PASS`** (`G3` PASS — `100.0%` coverage across all `5` missingness regimes including Combined Selection Bias + MNAR!)
- **Workstream C (Fallible-Verifier Rogan–Gladen):** **`MIXED`** (`G4` FAIL — `+75.9%` symmetric MAE reduction & `100.0%` weak-J abstention passed, while asymmetric `Se=0.95, Sp=0.80` near `R*=0.80` had accidental naive bias cancellation!)
- **Workstream D (Audit Allocation & Post-Throttle Recovery):** **`MIXED`** (`G5` FAIL — `-61.1%` / `-53.8%` audit cost savings & `100%` miscal detection passed, but low `p_floor` + strict FWER limited 100-step recovery detection to `20.0%`–`27.5%` across all 6 policies!)
- **Workstream E (Intermediate-Risk & Closed-Loop `PRG -> Planner`):** **`PASS`** (`G6` & **`G7` PASS** — closed-loop empirical `PRG -> Planner` achieved `97.7%` safe completion and `+2.69` / `+5.04` NET utility over static baselines after subtracting real audit expenditure!)
- **Integrity & Replay (`G8`):** **`PASS`** (`100%` deterministic regime replay, `0` historical overwrites, `0` commitment drift, all ancestors intact).

| Gate | Requirement | Verified Sealed Outcome | Verdict |
|---|---|---|---|
| **`G0`** | Parent integrity, reconciliation & `n = 120` dev calibration | Frozen `OSG-02/01/00/NEON` intact, `PHOENIX_DIFF_COUNT = 0`, threshold receipt sealed; `n = 120` held-out dev FWER: `A3=0.0%`, `A4=4.2% (UCB 9.5%)`, `A5=5.0% (UCB 10.6%, Confirm 0.0%)` vs `A2=100.0%` | **PASS** |
| **`G1`** | Sealed stationary FWER `< 10%` (`n = 100`/stratum) | `A3`: `0% / 1% / 1%`; `A4`: `1% / 3% / 5%`; `A5`: `3% / 9% / 8%` (Confirm: `0% / 2% / 1%`) across `StableHom` / `StableHet` / `Simpson` (`LongHorizon T=500`: `A3=1%`, `A4=2%`, `A5=3%`) vs `A2=100%` | **PASS** |
| **`G2`** | Dynamic adaptation vs static & EWMA | `A4` beat static `A1` on all `4` dynamic regimes (`StableHet` delta `+0.00009`); `A5` lagged `A1` slightly on `ProviderRecovery` (`0.1606 vs 0.1584`) & `Repeated` (`0.1719 vs 0.1693`); **`A_EWMA` won every dynamic regime (`0.1000–0.1464`)** -> `ND-OSG02R1-01` | **FAIL** |
| **`G3`** | Stratum-weighted Manski partial-ID coverage | **`100.0%`** 95% finite-sample band coverage across all `5` regimes (`W = 0.160–0.319`), vs `100%` IPW point failure on `ErrorDependent_MNAR` & `CombinedSelectionBiasAndMNAR` | **PASS** |
| **`G4`** | Rogan–Gladen verifier correction & `J_LCB <= 0.20` floor | `SymmetricKnown` **`-75.9%`** MAE (`97.5%` cov), `WeakDiscrimination` **`100.0%`** abstention, `CorrelatedFailure` honestly fails (`-148.6%`); `Asymmetric` at `R=0.82 ~= R*=0.80` had accidental naive cancellation (`0.0131 vs 0.0134`, `100%` cov) -> `ND-OSG02R1-02` | **FAIL** |
| **`G5`** | Audit allocation & recovery after throttling | `PostConfirmThrottle` (`567.6`, `-61.1%` cost) & `RegimeAware` (`674.4`, `-53.8%` cost) achieve `100%` miscal detection & beat `Frozen`/`Uniform` under equal-budget (`35` audits), but 100-step recovery rate capped at `20.0%`–`27.5%` (`< 85%`) -> `ND-OSG02R1-03` | **FAIL** |
| **`G6`** | Intermediate-risk (`0.20..0.40`), cold-start & partial-ID planning | `UncertaintyAware_AdaptiveReserve` achieves **`96.0%` safe (`U = 8.75`, `0.000` gap to `ExactOPub`)**, beating `Plain_AndOr` (`5.54`), `FixedReserve` (`7.13`), & `FrozenOSG02` (`8.12`, `+33.4 pp` on `PartialIdMnarInterval`) | **PASS** |
| **`G7`** | Closed-loop online empirical `PRG -> Planner` (`40` × `120` eps) | `ClosedLoop_TwoStageRegime_PRG` achieves **`97.7%` safe**, **`NetU = 8.83`** (vs `Oracle = 8.86`), beating `StaticAndOr` (**`+2.691`**, CI `[+2.59, +2.79]`) & `FixedReserve` (**`+5.045`**, CI `[+5.00, +5.09]`) after real audit costs | **PASS** |
| **`G8`** | Replay, authority, publication & parent preservation | `100%` deterministic regime replay, `0` historical overwrites, `0` unauthorized transitions, `0` commitment drift, all ancestors byte-identical | **PASS** |

---

## 2. Detailed Sealed Results Across Workstreams `A`–`E`

### 2.1 Workstream A: Stationary FWER (`G1`) & Dynamic MAE vs `A_EWMA` (`G2`)

| Regime (`n`, `T`) | `A1 Static` MAE | `A_EWMA` MAE | `A2 FrzOSG02` FWER | `A3 RandAud` MAE (FWER) | `A4 VarNorm` MAE (FWER) | `A5 TwoStage` MAE (Alarm / Conf) | `A6 Oracle` MAE |
|---|---:|---:|---:|---:|---:|---:|---:|
| `StableHomogeneous` (`100`, `250`) | `0.0454` | `0.0502` | `100.0%` | `0.0548` (`0.0%`) | `0.0457` (`1.0%`) | **`0.0453`** (`3.0% / 0.0%`) | `0.0454` |
| `StableHeterogeneous` (`100`, `250`) | `0.0753` | `0.0768` | `100.0%` | `0.0875` (`1.0%`) | **`0.0753`** (`3.0%`) | **`0.0753`** (`9.0% / 2.0%`) | `0.0753` |
| `SimpsonMixtureShift` (`100`, `250`) | `0.0830` | `0.0871` | `100.0%` | `0.0947` (`1.0%`) | `0.0835` (`5.0%`) | `0.0834` (`8.0% / 1.0%`) | `0.0830` |
| `LongHorizon_T500` (`100`, `500`) | `0.0573` | `0.0616` | `100.0%` | `0.0676` (`1.0%`) | **`0.0571`** (`2.0%`) | `0.0573` (`3.0% / 1.0%`) | `0.0573` |
| `CorrelatedObsErrors` (`40`, `250`) | `0.0612` | `0.0669` | `100.0%` | `0.0682` (**`0.0%`**) | `0.0691` (`25.0%`) | `0.0666` (`27.5% / 10.0%`) | `0.0612` |
| `AbruptDegradation` (`40`, `250`) | `0.1611` | **`0.1118`** | — | `0.1524` (`d=60.6`) | `0.1310` (`d=41.1`) | `0.1445` (`d=38.2 / c=62.3`) | `0.0806` |
| `GradualDegradation` (`40`, `250`) | `0.1483` | **`0.1000`** | — | `0.1403` (`d=124.7`) | `0.1247` (`d=89.4`) | `0.1380` (`d=83.7 / c=120.3`) | `0.0839` |
| `ProviderRecovery` (`40`, `250`) | `0.1584` | **`0.1367`** | — | `0.1585` | `0.1518` (`r=19.7`) | `0.1606` (`r=29.8 / c=40.2`) | `0.0863` |
| `RepeatedDegAndRec` (`40`, `320`) | `0.1693` | **`0.1464`** | — | `0.1713` | `0.1595` | `0.1719` | `0.0972` |
| `DelayedVerification` (`40`, `250`) | `0.1729` | **`0.1304`** | — | `0.1766` | `0.1482` (`d=52.8`) | `0.1576` (`d=49.1 / c=76.1`) | `0.0992` |

### 2.2 Workstreams B & C: Partial Identification (`G3`) & Rogan–Gladen (`G4`)
- **Workstream B (`G3 = PASS`):** Across `MCAR`, `ContextDependent`, `ErrorDependent_MNAR`, `ChangingAvailability`, and `CombinedSelectionBiasAndMNAR`, `StratumWeightedManski_CI95` achieved **`100.0%`** coverage in all 5 regimes (widths `0.319, 0.225, 0.160, 0.315, 0.274`), whereas naive `IPW` point 95% CIs failed on **`100.0%`** of `ErrorDependent_MNAR` (`MAE = 0.0926`) and `CombinedSelectionBiasAndMNAR` (`MAE = 0.1199`) streams.
- **Workstream C (`G4 = FAIL`):** `SymmetricKnownSeSp` (`J = 0.84`): MAE `0.0527 -> 0.0127` (**`-75.9%`**, `97.5%` cov); `WeakDiscrimination_Abstain` (`J = 0.14`): **`100.0%`** safe abstention; `BorderlineEstimatedJ` (`J = 0.30`): **`72.5%`** abstention, `100.0%` cov when identified; `AsymmetricEstimatedSeSp` (`Se=0.95, Sp=0.80`): accidental naive cancellation near `R* = 0.80` (`0.0131` vs `0.0134`, `100.0%` cov, `ND-OSG02R1-02`); `CorrelatedProviderVerifierFailure`: fails honestly (`0.0464 -> 0.1153`, `0.0%` cov).

### 2.3 Workstreams D & E: Audit Frontier (`G5`), Intermediate Risk (`G6`) & Closed-Loop `PRG -> Planner` (`G7`)
- **Workstream D (`G5 = FAIL`):** Full frontier costs: `PostConfirmationThrottling = 567.6` (`-61.1%`), `RegimeAwareAuditing = 674.4` (`-53.8%`), `UniformRandom = 767.2`, `FrozenOSG02_RiskDirected = 1,458.4`; all achieved `97.5%–100%` miscalibration detection, while 100-step recovery detection stayed `10.0%–27.5%` (`ND-OSG02R1-03`). Under equal-budget (`35` audits), `PostConfirmationThrottling` (`12.5%` rec) and `RegimeAwareAuditing` (`10.0%` rec) beat `Frozen` (`0.0%`) and `Uniform` (`2.5%`).
- **Workstream E Condition 1 (`G6 = PASS`, `150` worlds):** Combined utility: `UncertaintyAware_AdaptiveReserve = 8.75` (`96.0%` safe, exact match to `ExactOPub = 8.75`; `OClair = 8.88`) > `FrozenOSG02 = 8.12` (`89.3%`) > `FixedReserve = 7.13` (`78.0%`) > `Plain_AndOrPath = 5.54` (`62.0%`). On `PartialIdMnarInterval`, `UncertaintyAware` achieved **`96.7%` vs `63.3%`** for `FrozenOSG02`.
- **Workstream E Condition 2 (`G7 = PASS`, `40` streams × `120` episodes):**

| Arm | `ColdStart (0..30)` NetU | `SteadyState (30..70)` NetU | `PostDrift (70..120)` NetU (Safe%) | `Combined (0..120)` GrossU / AudCost / **NetU** |
|---|---:|---:|---:|---|
| `ClosedLoop_StaticAndOr` | `8.68` | `8.69` | `2.58` (`31.8%`) | `6.14` / `0.00` / **`6.14`** |
| `ClosedLoop_FixedReserve` | `0.00` | `0.00` | `9.10` (`100.0%`) | `3.79` / `0.00` / **`3.79`** |
| `ClosedLoop_ImmediateReset_PRG` | `8.59` | `8.71` | `9.08` (`100.0%`) | `8.87` / `0.34` / **`8.84`** |
| **`ClosedLoop_TwoStageRegime_PRG`** | **`8.59`** | **`8.71`** | **`9.08` (`100.0%`)** | `8.87` / `0.36` / **`8.83`** (`97.7%` safe) |
| `ClosedLoop_OracleTrueRisk` | `8.68` | `8.69` | `9.10` (`100.0%`) | `8.86` / `0.00` / **`8.86`** |

---

## 3. Architectural Synthesis & Stop Boundary

`OSG-02-R1` cleanly separates what works in practice from what remains bounded by statistical information limits:
1. **Use `A_EWMA` (smooth discounting)** for continuous prequential reliability tracking, paired with **FWER-calibrated `A4`/`A5` (`< 10%` FWER, `G1 PASS`)** for discrete operational regime governance (`Suspected` reserve tightening + confirmation audits) and **stratum-weighted Manski CI95 bands (`G3 PASS`)** whenever verification availability is incomplete.
2. **Closed-loop empirical operational memory genuinely improves operational behavior (`G7 PASS`)**, recovering `99.7%` of oracle net utility (`8.83` vs `8.86`) even after paying real statistical audit costs.

**Stopping cleanly at `OSG-02-R1` closeout.** No automatic `R2`, no live neural execution, no `Frizz`/`WITNESS` protected access, and zero ancestor modifications.

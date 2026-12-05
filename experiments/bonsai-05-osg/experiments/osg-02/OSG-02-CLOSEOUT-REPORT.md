# BONSAI-05 · OSG-02 CLOSEOUT REPORT
**Experiment ID:** `OSG-02` — *Authenticated Operational State, Empirical Provider Reliability & Verification-Aware Acquisition*
**Program:** `BONSAI-05` / Operational State Fabric
**Parent Frozen Binding:** `OSG-01` (`OSG-01-CLOSEOUT-MANIFEST.json` SHA-256: `f0f340a2aa38a0abf71d9331d100b1a2bbd8223d1af4893f07928cece488d0a7`)
**Pre-Eval Commitment Manifest SHA-256:** `ce3a8593e35c5d62915e019cfef8f41af77c18c47414954baf0b025c4321f3b2` (`0` post-seal drift)

---

## 1. Independent Workstream Dispositions & Gate Verdicts (`G0`–`G9`)

Following `AMD-08`, each workstream is judged independently and failures are preserved without post-seal retuning:
- **Workstream `02-A` (Authenticated Dual-Tree State & Scaling to `N = 262,144`):** **`PASS`** (`G1`, `G2`, `G3`, `G4` ALL PASS)
- **Workstream `02-B` (PRG, Unbiased Auditing & Stochastic Verification Reserves):** **`MIXED`** (`G6`, `G7`, `G8` PASS; **`G5 = FAIL`** due to `100%` IPW false-alarm inflation in `HierarchicalDriftAware` on `Stable` streams — while selection-bias correction, hierarchical context shrinkage, and drift/recovery MAE gains all passed!)
- **Workstream `02-C` (Archived Real-Brick Interface Readiness):** **`PASS_CONDITIONAL`** (`G9`: `Neon F01 / D2 / LFM3 V2-B = VERIFIED_ARCHIVED_DEV`; `Frizz / WITNESS = NOT_DEMONSTRATED`)

| Gate | Requirement | Verified Sealed Outcome | Verdict |
|---|---|---|---|
| **`G0`** | Dev validity & frozen-parent integrity | `100%` dev parity/integrity, `0` eval opened pre-seal, frozen `OSG-01`/`OSG-00`/`NEON` intact, `PHOENIX_DIFF_COUNT = 0` | **PASS** |
| **`G1`** | Semantic & Merkle root parity | `100%` exact parity (`MerklePerLeaf == MerkleBatched == MerkleFullRebuild`) against canonical records (`N = 1,024`) | **PASS** |
| **`G2`** | Atomic publication, proofs, dual-tree & rollback integrity | **`7/7`** adversarial checks pass: inclusion (`1,539 B`) & non-inclusion (`3,455 B`) proofs, omitted/substituted detection, crash isolation, checkpoint/idempotency, PRG isolation & historical replay, trusted-anchor rollback & history-substitution detection, stale root rejection | **PASS** |
| **`G3`** | Authority & typed publication boundaries | **`3/3`** checks pass: `0` unauthorized transitions, `ProvisionalObservation` rejected where `VerifiedDocumentaryEvidence` required, pending stale-PRG freshness policy enforced | **PASS** |
| **`G4`** | Authenticated scaling frontier (`1,024`–`262,144`) | **`99/99`** configs `100%` independent root parity; `N = 262,144` `0.1%` batched = `120.3 µs` (`816x` faster than rebuild `98.2 ms`), `Peak RSS = 178.1 MiB`; `D_s != D_m != D_c` proven on shielded cascades | **PASS** |
| **`G5`** | Empirical PRG calibration, hierarchy & drift control | Selection-bias MAE reduction **`94.47%` (Strat) / `93.87%` (IPW)** (`PASS`); hierarchy beats pooled on `Stable` & unreg context on `RareContext` (`PASS`); drift beats static on `Abrupt`/`Gradual`/`Recovery` (`PASS`); **HOWEVER `Stable` false-alarm rate = `100%` (`30/30` > `15%` gate) -> `ND-OSG02-01`** | **FAIL** |
| **`G6`** | Silent-fault detection & statistical auditing | `UniformRandom`, `StratifiedProviderContext`, `RiskDirectedWithFloor` all achieve **`100%`** silent-miscalibration detection (`MAE = 0.060–0.064` vs `ConflictOnly = 0.658`, `NoAudit = 0.292`) | **PASS** |
| **`G7`** | Stochastic verification-reserve planning (`100` eval worlds) | `AdaptiveReserve` achieves **`+70.0 pp`** over `AndOrPath` on `ConflictProne` (`92%` vs `22%`, CI `[+56, +82] pp`) AND **`+94.0 pp`** over `FixedReserve` on `CleanReliable` (`94%` vs `0%`, CI `[+86, +100] pp`), matching **`ExactOPub`** (`U = 8.41`, gap `0.000`) | **PASS** |
| **`G8`** | Complete false-closure & signed-adversarial accounting | `0/32` on mandatory `P8`; transparent residual risk `96/128` (`32/32` each on `SilentUncontested`, `ForgedUnauth`, `ForgedSigned` with `100%` valid MAC signatures) | **PASS** |
| **`G9`** | Archived brick interface readiness (`AMD-06`) | `Neon F01`, `D2_DetRel_PureCues_Abstain`, `LFM3-Frozen V2-B` = **`VERIFIED_ARCHIVED_DEV`**; `Frizz` & `WITNESS` = **`NOT_DEMONSTRATED`** | **PASS** |

---

## 2. Workstream `02-A`: Authenticated Dual-State Scaling (`N = 1,024 .. 262,144`)

| `N` | Pattern | Frac | `D_s` / `D_m` / `D_c` | Hash Ops (`PerLeaf / Batched / Rebuild`) | Latency `µs` (`PerLeaf / Batched / Rebuild / Canon`) | Proofs (`Inc / NonInc`) |
|---:|---|---:|---|---:|---:|---:|
| `4,096` | `clustered` | `0.1%` | `4 / 4 / 4` | `52 / 17 / 8,191` | `9.8 / 4.2 / 1,298.5 / 169.1` | `1,541 / 3,220 B` |
| `4,096` | `clustered` | `10.0%` | `410 / 410 / 410` | `5,330 / 826 / 8,191` | `1,109.7 / 147.2 / 1,317.3 / 173.4` | `1,532 / 3,202 B` |
| `4,096` | `dispersed` | `10.0%` | `410 / 410 / 410` | `5,330 / 2,104 / 8,191` | `1,022.3 / 381.7 / 1,322.6 / 160.6` | `1,495 / 3,127 B` |
| `65,536` | `shielded_50pct` | `50.0%` | **`32,768 / 16,384 / 49,152`** | `884,736 / 98,306 / 262,143` | `175,889 / 21,229 / 46,185 / CAPPED` | `2,154 / 4,448 B` |
| `262,144` | `clustered` | `0.1%` | `262 / 262 / 262` | `4,978 / 538 / 524,287` | `958.3 / 120.3 / 98,175 / CAPPED` | `2,264 / 4,668 B` |
| `262,144` | `clustered` | `10.0%` | `26,214 / 26,214 / 26,214` | `498,066 / 52,437 / 524,287` | `96,277 / 10,991 / 99,198 / CAPPED` | `2,270 / 4,680 B` |
| `262,144` | `dispersed` | `25.0%` | `65,536 / 65,536 / 65,536` | `1,245,184 / 262,143 / 524,287` | `280,300 / 65,201 / 99,429 / CAPPED` | `2,277 / 4,693 B` |
| `262,144` | `clustered` | `100.0%` | `262,144 / 262,144 / 262,144` | `4,980,736 / 524,287 / 524,287` | `1,018,810 / 110,445 / 105,162 / CAPPED` | `2,273 / 4,686 B` |

- **Key Architectural Confirmation:** `Batched` Merkle updates cut `0.1%` certification at `N = 262,144` to **`120.3 µs`** (`816x` faster than full rebuild, `Peak RSS = 178.1 MiB`), while `50%` semantic shielding proves **`D_s != D_m != D_c`** (`32,768` structural vs `16,384` semantic vs `49,152` commitment leaves) and dispersed updates require `2x` more internal ancestor hashing than clustered updates.

---

## 3. Workstream `02-B`: Selection Bias, Temporal PRG, Audits & Stochastic Reserves

### 3.1 Selective-Label Bias Benchmark (`30` Sealed Eval Streams × `500` Obs, True Mean `0.8229`)

| Estimator | Mean Est | Mean Bias | MAE | RMSE | Mean `n_eff` | 95% CI Coverage |
|---|---:|---:|---:|---:|---:|---:|
| `SelfDeclared` | `0.9500` | `+0.1271` | `0.1271` | `0.1290` | `0.0` | — |
| `UnweightedPooled` | `0.5553` | **`-0.2675`** | `0.2675` | `0.2688` | `162.5` | — |
| `RandomAuditOnly` (`p=0.15`) | `0.8166` | `-0.0063` | `0.0328` | `0.0406` | `79.0` | `96.7%` |
| **`StratifiedRecombined`** | **`0.8220`** | **`-0.0009`** | **`0.0148`** (`-94.5%`) | `0.0177` | `162.5` | `90.0%` |
| **`NormalizedIPW` (Hajek)** | **`0.8256`** | **`+0.0028`** | **`0.0164`** (`-93.9%`) | `0.0201` | `93.2` | **`96.7%`** |
| *Control: MNAR Unavailable (`60%`)* | — | `+0.0942` | `0.0942` | — | — | *(Unidentifiable)* |
| *Control: Fallible Verifier `P7` (`92%`)* | — | `-0.0505` | `0.0525` | — | — | *(Attenuated)* |

### 3.2 Hierarchical Context & Temporal Drift/Recovery (`210` Sealed Eval Streams, Strict Prequential)

| Regime | `PooledSeq` MAE | `ContextCond` MAE | `HierShrinkage` MAE | `HierDriftAware` MAE | Drift / Recovery Notes |
|---|---:|---:|---:|---:|---|
| `Stable` | `0.1464` | `0.0866` | **`0.0864`** | `0.1060` | **`100%` (`30/30`) false alarms -> `G5 FAIL` (`ND-OSG02-01`)** |
| `RareContext` | `0.0479` | `0.1504` | **`0.0754`** | `0.0958` | Shrinkage halves unregularized rare-context error (`-49.9%`) |
| `AbruptDegradation` | `0.1550` | `0.1581` | `0.1571` | **`0.1184`** | Mean drift detection delay = `2.9` steps |
| `GradualDegradation` | `0.1392` | `0.1436` | `0.1425` | **`0.1162`** | Brier `0.2006` vs `0.2095` static |
| `ProviderRecovery` | `0.1567` | `0.1610` | `0.1599` | **`0.1253`** | Drift delay `4.7` steps; **recovery delay `19.1` steps** |
| `ProviderRevision` | **`0.0685`** | `0.0758` | `0.0729` | `0.1036` | Explicit revision isolation works cleanly without resets |
| `DelayedUnavailableMNAR` | `0.1186` | `0.0993` | **`0.0834`** | `0.0936` | Residual MNAR bias remains across all models |

### 3.3 Stochastic Verification-Reserve Planning (`50` ConflictProne + `50` CleanReliable Eval Worlds)

| Planner | `ConflictProne` Safe | `CleanReliable` Safe | `Combined` Safe | `Combined` BudBlk | Mean Cost | Mean Unused Res | `Combined` Utility `U` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `Fixed` / `Greedy` / `AndOrPath` | `22.0%` | `94.0%` | `58.0%` | `40.0%` | `7.50` | `0.00` | `5.05` |
| `Random` (`3` seeds) | `45.3%` | `94.0%` | `69.7%` | `28.3%` | `7.97` | `0.16` | `6.17` |
| `FixedReserve` | `92.0%` | **`0.0%`** | `46.0%` | `53.0%` | `4.40` | `2.48` | `4.16` |
| **`AdaptiveReserve`** | **`92.0%`** | **`94.0%`** | **`93.0%`** | **`5.0%`** | `8.90` | `0.48` | **`8.41`** |
| **`ExactOPub`** *(observable belief DP)* | `92.0%` | `94.0%` | `93.0%` | `5.0%` | `8.90` | `0.48` | **`8.41`** |
| `OClair` *(hindsight bound)* | `92.0%` | `94.0%` | `93.0%` | `7.0%` | `8.00` | `0.39` | `8.50` |

---

## 4. Recommended Successor Direction (`HOLD`)

`OSG-02` stops cleanly at closeout. Because `02-A` (`G1`–`G4`), `02-B` selection bias/audits/reserves/adversarial (`G6`–`G8`), and `02-C` archived Neon readiness (`G9`) all succeeded while **`G5` specifically failed on IPW-weighted changepoint false-alarm calibration (`ND-OSG02-01`)**, any targeted successor (`OSG-02-R1` or `OSG-03`) should remain on **HOLD** pending owner and dual-scientist authorization to test:
1. **Variance-Normalized IPW Changepoint Detection** (`n_eff`-normalized sequential CUSUM / martingale test fixing `ND-OSG02-01` under pre-registered dev calibration),
2. **Manski-style Partial-Identification Interval Bounds** for MNAR unavailable verification (`ND-OSG02-02`) and Rogan-Gladen correction for fallible verifiers (`ND-OSG02-03`),
3. **Budget-Throttled Risk-Directed Auditing** fixing `ND-OSG02-06`.

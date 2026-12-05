# Stage 0B.1 Delayed Credit, Non-Stationary Recovery & Return Report

- **Campaign:** `fpi-00-plastic-interface-0b-v01`
- **Evaluation Split:** `DEV_CONFIRM` (`1,152` worlds = `73,728` events: `36,864` `IMMEDIATE` / `36,864` `DELAYED8`)
- **Causal History Ceiling:** `PublicHistorySolver_Diag` (`0.96239` acc, `0.08378` clipped NLL)

---

## 1. Delayed-Feedback Chronology (`IMMEDIATE` vs `DELAYED8`)

Under `DELAYED8`, informative action feedback arrives 8 events after the triggering context, creating an interference window where intermediate observations must be reconciled without corrupting rule beliefs.

| Model (`W64`, `s0` / `s1` or deterministic) | `IMMEDIATE` Acc | `IMMEDIATE` Clipped NLL | `DELAYED8` Acc | `DELAYED8` Clipped NLL | `IMM - D8` Acc Gap |
|---|---|---|---|---|---|
| `PublicHistorySolver_Diag` (ceiling) | `0.97534` | `0.05063` | `0.94944` | `0.11693` | `-2.59 pp` |
| `B8_PublicBayesFilter` | `0.86656` | `0.40967` | `0.78961` | `0.54931` | `-7.70 pp` |
| `B3_DecayedEvidence_g0.95_a0.5` | `0.81776` | `0.43262` | `0.77013` | `0.52137` | `-4.76 pp` |
| `B6b_KeyDeltaSGD_lr1.5_dec0.02` | `0.82514` | `0.44667` | `0.76180` | `0.57491` | `-6.33 pp` |
| `R0_Plain_GRU` (`s0` / `s1`) | `0.85371` / `0.85343` | `0.38300` / — | `0.80911` / `0.79888` | `0.48271` / — | `-4.46` / `-5.46 pp` |
| `R1_Addressable_Fixed_GRU` (`s0` / `s1`) | `0.87318` / `0.87302` | `0.29773` / — | `0.83618` / `0.83835` | `0.37553` / — | `-3.70` / `-3.47 pp` |
| `CMM_Ctrl_T4` (`s0` / `s1`) | `0.91911` / `0.92215` | `0.23783` / — | `0.85539` / `0.85300` | `0.41203` / — | `-6.37` / `-6.92 pp` |
| `CMM_MatchedFixedP_T4` (`s0` / `s1`) | `0.91943` / `0.91694` | `0.23917` / — | `0.85571` / `0.84863` | `0.40508` / — | `-6.37` / `-6.83 pp` |
| **`PlasticCTM_FastP_T4` (`s0` / `s1`)** | **`0.93321` / `0.93259`** | **`0.20211` / `0.20469`** | **`0.86873` / `0.86136`** | **`0.36473` / `0.38211`** | `-6.45` / `-7.12 pp` |
| `PlasticCTM_ZeroP_CI01` (`s0` / `s1`) | `0.88298` / `0.89035` | `0.33249` / — | `0.81321` / `0.79495` | `0.50313` / — | `-6.98` / `-9.54 pp` |

Key findings:
- **Uniform uplift under both schedules:** At `W64`, `PlasticCTM_FastP_T4` beats `CMM_Ctrl` and `CMM_MatchedFixedP` on BOTH `IMMEDIATE` (`+1.04` to `+1.57 pp` acc, `-0.036 nats` NLL) AND `DELAYED8` (`+0.84` to `+1.33 pp` acc, `-0.047 nats` NLL on `s0`). Notice `PlasticCTM_FastP` also cuts `W32` `IMMEDIATE` NLL from `0.28238` (`CMM_Ctrl`) down to `0.22371` (`-0.059 nats`) and `DELAYED8` NLL from `0.47152` down to `0.42777` (`-0.044 nats`).
- **Residual delayed-credit bottleneck:** `PlasticCTM` retains an `~6.45–7.12 pp` gap between `IMMEDIATE` (`0.933`) and `DELAYED8` (`0.861–0.869`), compared to only `-2.59 pp` for `PublicHistorySolver_Diag` (`0.975 -> 0.949`). Similarly, `recovery_7_of_8_rate` is `0.65191` (`751/1152`) vs `0.89149` (`1027/1152`) for `PublicHistorySolver_Diag` and `0.66667`/`0.65538` (`768`/`755`) for `CMM_Ctrl` — fast weights improve overall probability calibration and late recovery on `CYCLIC`/`RETURN`/`CONTRADICTORY_NOISE`, but do not yet close the explicit delayed-credit assignment gap (`sup_changed`: `0.666–0.684` vs `0.899`).

---

## 2. Non-Stationary Regime Family Matrix (`W64` Tie-Aware Accuracy)

| Arm (`W64_s0` / `s1` or ref) | `STABLE` | `SINGLE_SW` | `RETURN` | `CYCLIC` | `GRAD_DRIFT` | `TEMP_RULE` | `CONTRA_NOISE` | `POISON_BURST` |
|---|---|---|---|---|---|---|---|---|
| `B8_PublicBayesFilter` | `0.89638` | `0.83507` | `0.79590` | `0.74208` | `0.81662` | `0.83322` | `0.86806` | `0.83735` |
| `R1_Addressable_Fixed_GRU` (`s0`) | `0.93707` | `0.81641` | `0.82292` | `0.75911` | `0.81120` | `0.87391` | `0.89453` | `0.92231` |
| `CMM_Ctrl_T4` (`s0` / `s1`) | `0.96278` / `0.96061` | `0.89160` / `0.88444` | `0.84766` / `0.84711` | `0.77615` / `0.77365` | `0.88064` / `0.87598` | `0.89117` / `0.89974` | `0.89638` / `0.90603` | `0.95161` / `0.95302` |
| `CMM_MatchedFixedP` (`s0` / `s1`) | `0.96300` / `0.95768` | `0.88390` / `0.87619` | `0.85113` / `0.84408` | `0.77908` / `0.76714` | `0.88010` / `0.87164` | `0.89323` / `0.89225` | `0.89855` / `0.90473` | `0.95161` / `0.94857` |
| **`PlasticCTM_FastP` (`s0` / `s1`)** | **`0.96853` / `0.96636`** | **`0.89768` / `0.88824`** | **`0.86675` / `0.86426`** | **`0.81293` / `0.80046`** | **`0.88151` / `0.88010`** | **`0.90625` / `0.90256`** | **`0.91895` / `0.92036`** | **`0.95519` / `0.95345`** |
| `PublicHistorySolver_Diag` | `0.98470` | `0.97059` | `0.95117` | `0.94694` | `0.95182` | `0.96105` | `0.94770` | `0.98513` |

Every single one of the 8 regime families improves under `PlasticCTM_FastP` across both seeds (`W64` & `W32`), with the sharpest gains concentrated precisely in recurring (`CYCLIC`: `+2.68 to +3.68 pp` over `CMM_Ctrl`, `+4.85 to +5.72 pp` at `W32`), returning (`RETURN`: `+1.72 to +1.91 pp` at `W64`), and noisy (`CONTRADICTORY_NOISE`: `+1.43 to +2.26 pp` at `W64`) worlds.

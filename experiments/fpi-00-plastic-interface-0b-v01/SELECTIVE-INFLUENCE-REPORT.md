# Stage 0B.1 Selective Influence & Context-Isolation Report

- **Campaign:** `fpi-00-plastic-interface-0b-v01`
- **Target Arms:** `PlasticCTM_FastP_T4_W64` vs `PlasticCTM_ZeroP_CI01_W64` (plus `W32` and `CI-07` probe comparisons)
- **Objective:** Quantify how `P_t` modifies policy distributions (`KL`, `TV`, `max |Delta p|`), verify selective shielding of immutable `ctx1` knowledge under ongoing plasticity (`CI-09`), and examine first-encounter vs return generalization (`CI-10`).

---

## 1. `CI-09` Selective Policy Influence & Protected `ctx1` Integrity

Comparing full `PlasticCTM_FastP_T4` against identical-checkpoint `CI-01` zero-plasticity (`P_t = 0` for all `t`):

| Width / Seed | Normal `acc` | `ZeroP` `acc` | `mean KL` | `mean TV` | `max |Delta p|` | Normal `ctx1_late` | `ZeroP` `ctx1_late` | Net `ctx1` Effect |
|---|---|---|---|---|---|---|---|---|
| `W64_s20261204` | `0.90097` | `0.84809` | `0.159687` | `0.139668` | `0.981163` | `0.99653` | `0.90928` | **`+8.73 pp`** |
| `W64_s20261205` | `0.89697` | `0.84265` | `0.158971` | `0.143160` | `0.909029` | `0.99718` | `0.90007` | **`+9.71 pp`** |
| `W32_s20261204` | `0.88505` | `0.84300` | — | — | — | `0.99913` | `0.93280` | **`+6.63 pp`** |
| `W32_s20261205` | `0.88097` | `0.83218` | — | — | — | `0.99935` | `0.93627` | **`+6.31 pp`** |

Key conclusion: Turning off `P_t` does not reveal passive interference on protected context `ctx1`; instead, active learned plasticity **raises** `ctx1_late` from `0.900–0.909` to `0.997` at `W64` (and `0.933–0.936` to `0.999` at `W32`), while simultaneously enabling large selective prediction shifts (`max |Delta p| = 0.909–0.981`) where evidence demands switching.

---

## 2. `CI-07` Paired Counterfactual Forks on Steps `33..40` (`192` Worlds, `W64_s0`)

Holding shared history through step `32` identical and branching feedback over `33..40` into three counterfactual arms:

| Fork Arm (`33..40`) | Overall Probe (`33..40`) | Mutable Source-Key Probe | Protected `ctx1` Probe |
|---|---|---|---|
| `genuine` feedback | `0.75391` | `0.73030` | **`0.99740`** |
| `withhold` feedback (`feedback=None`) | `0.75391` | `0.73333` | `0.98698` |
| `sham` mismatched feedback | `0.73698` | **`0.66364`** (`-6.67 pp`) | **`0.90885`** (`-8.85 pp`) |

-Genuine feedback preserves protected `ctx1` accuracy at `0.99740` (`+1.04 pp` over withholding feedback altogether at `0.98698`), while adversarial/sham feedback injected into `33..40` degrades both mutable (`-6.67 pp`) and protected (`-8.85 pp`) fork probes — proving that `PlasticCTM`'s updates are causally driven by feedback alignment, not blind drift.

---

## 3. `CI-10` Matched First-Encounter vs Return Generalization (`W64_s0`)

Comparing first encounter vs return encounter accuracy on matched regimes at early (`0..7`) and mid (`8..15`) rollout segments:

| Model (`DEV_CONFIRM`) | `first_0_7` | `return_0_7` | `Delta (return-first)` | `first_8_15` | `return_8_15` | `Delta (return-first)` |
|---|---|---|---|---|---|---|
| `B8_PublicBayesFilter` | `0.59462` | `0.69878` | `+0.10416` | `0.92188` | `0.95226` | `+0.03038` |
| `B6_OnlineReadout` (`W64_s0`) | `0.37240` | `0.72049` | `+0.34809` | `0.51215` | `0.87760` | `+0.36545` |
| `CMM_Ctrl_T4` (`W64_s0`) | `0.58247` | `0.65365` | `+0.07118` | `0.85764` | **`0.83594`** (`-2.17 pp`) | `-0.02170` |
| **`PlasticCTM_FastP_T4` (`W64_s0`)** | **`0.61111`** | **`0.70139`** | `+0.09028` | **`0.87760`** | **`0.91319`** (`+3.56 pp`) | **`+0.03559`** |

Crucial mechanistic finding: Between steps `8..15`, fixed-transform `CMM_Ctrl_T4` actually **loses `-2.17 pp`** on return encounters relative to first encounters (`0.85764 -> 0.83594`), whereas `PlasticCTM_FastP_T4` **gains `+3.56 pp`** (`0.87760 -> 0.91319`) — a `+7.73 pp` return-encounter advantage over `CMM_Ctrl` (`0.91319` vs `0.83594`).

---

## 4. `CI-08` Schedule & Correspondence Shifts (`W64_s0`)

Accuracy across unseen delayed-feedback split points (`split0`, `split8`, `split16` ref, `split24`) and correspondence shift (`split16_MATCH_ONLY`):

| Model (`W64_s0` / `B8`) | `split0_G4` | `split8_G4` | `split16_G4_ref` | `split24_G4` | `split16_MATCH_ONLY` |
|---|---|---|---|---|---|
| `B8_PublicBayesFilter` | `0.82210` | `0.82487` | `0.82865` | `0.82951` | `0.83236` |
| `R0_Plain_GRU` | `0.81812` | `0.82495` | `0.83333` | `0.83846` | **`0.74259`** (`-9.07 pp`) |
| `R1_Addressable_Fixed_GRU` | `0.82642` | `0.84631` | `0.85527` | `0.85331` | `0.85120` |
| `CMM_Ctrl_T4` | `0.88554` | `0.88562` | `0.88839` | `0.88847` | `0.89636` |
| **`PlasticCTM_FastP_T4`** | **`0.89233`** | **`0.89864`** | **`0.90149`** | **`0.90365`** | **`0.90926`** |

While plain GRU (`R0`) collapses by `-9.07 pp` under `MATCH_ONLY` correspondence shift, `PlasticCTM` remains monotonic and highest across every schedule split (`0.8923`–`0.9037`) and peaks at `0.90926` on `MATCH_ONLY`.

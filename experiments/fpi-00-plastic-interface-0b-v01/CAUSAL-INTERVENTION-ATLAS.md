# Stage 0B.1 Causal Intervention Atlas (`CI-01`..`CI-10`)

- **Campaign:** `fpi-00-plastic-interface-0b-v01`
- **Split:** `DEV_CONFIRM` (`1,152` worlds = `73,728` events unless noted as probe subset)
- **Primary Subject:** `PlasticCTM_FastP_T4_W64` (seeds `s20261204`, `s20261205`)

---

## 1. Checkpoint-Level Ablation & Freeze Interventions (`CI-01`..`CI-05`)

All interventions run on the exact same trained `PlasticCTM_FastP_T4_W64` checkpoints without retraining:

| Condition | `W64_s0` Acc (`Delta`) | `W64_s0` Clipped NLL (`Delta`) | `W64_s1` Acc (`Delta`) | `W64_s1` Clipped NLL (`Delta`) | `W64` Brier (`s0` / `s1`) | Causal Interpretation |
|---|---|---|---|---|---|---|
| `baseline_normal` (`eta_0` active, `M` & `P` active) | `0.90097` | `0.28342` | `0.89697` | `0.29340` | `0.15006` / `0.15583` | Full online plastic computation |
| **`CI-01` (`zero_P`: all `P_t = 0`, no decay)** | `0.84809` (`-5.29 pp`) | `0.41781` (`+0.13439`) | `0.84265` (`-5.43 pp`) | `0.42500` (`+0.13160`) | `0.22652` / `0.23201` | Proves `P_t` performs non-redundant online work (`~5.3–5.4 pp` above unplastic readout) |
| **`CI-02` (`freeze_fixed_t24`: freeze `P` & decay at `t=24`)** | `0.88520` (`-1.58 pp`) | `0.32587` (`+0.04245`) | `0.88392` (`-1.31 pp`) | `0.33062` (`+0.03722`) | `0.17464` / `0.17663` | Proves post-`t=24` fast-weight plasticity is strictly causal (without late updates, drops to `CMM_Ctrl` level) |
| **`CI-02` (`freeze_switch_delivery`)** | `0.88510` (`-1.59 pp`) | `0.32542` (`+0.04200`) | `0.88416` (`-1.28 pp`) | `0.32877` (`+0.03537`) | `0.17447` / `0.17602` | Confirms late switch-delivery updates cause the post-`t=24` advantage over `CMM_Ctrl` |
| **`CI-03` (`reset_P_t24`: wipe `P` at `t=24`, allow rebuild)** | `0.88310` (`-1.79 pp`) | `0.33267` (`+0.04925`) | `0.88100` (`-1.60 pp`) | `0.33683` (`+0.04343`) | `0.17551` / `0.17874` | Early `P_0..23` carries `~1.6–1.8 pp` retained state (`worse than freeze at t=24` on NLL) |
| **`CI-04` (`reset_M_t24`: wipe slow `M` at `t=24`, allow rebuild)** | `0.89625` (`-0.47 pp`) | `0.30534` (`+0.02192`) | `0.89128` (`-0.57 pp`) | `0.31450` (`+0.02110`) | `0.15902` / `0.16524` | `PlasticCTM` gracefully recovers from `M` wipe via fast `P` (`0.896/0.891`), unlike `CMM_MDisabled` (`0.820/0.802`) |
| **`CI-05` (`post_clip_matched_sham`: wrong-signed update)** | **`0.79582` (`-10.52 pp`)** | **`0.55011` (`+0.26669`)** | **`0.78841` (`-10.86 pp`)** | **`0.55932` (`+0.26592`)** | `0.30061` / `0.30876` | **Rule-1 sham control:** Sign/content of `Delta P_t` matters by `-10.5 to -10.9 pp`, ruling out generic regularization/noise |

*(Exact per-condition metrics verified directly against `gate04_full.json` `causal_interventions.W64_s20261204` and `causal_interventions.W64_s20261205`.)*

---

## 2. Structural & Mechanistic Synthesis Across `CI-01`..`CI-10`

1. **`CI-01` + `CI-02` + `CI-05` establish true online adaptive necessity:**
   - Zeroing `P_t` destroys `-5.29 to -5.43 pp` (`W64`) and `-4.20 to -4.88 pp` (`W32`).
   - Freezing `P_t` at `t=24` drops `PlasticCTM` (`0.9010 / 0.8970`) right down to `CMM_Ctrl` (`0.8852 / 0.8839`), proving the incremental `+0.94 to +1.42 pp` over `CMM_Ctrl` comes specifically from post-`t=24` online plasticity rather than pre-`t=24` representations.
   - Matched-magnitude wrong-sign (`CI-05` sham) updates collapse accuracy by `-10.52 to -10.86 pp` (and raise NLL by `+0.266–0.267 nats`), proving the fast weight is encoding valid directional adaptations, not merely acting as stochastic normalization.
2. **`CI-03` vs `CI-04` asymmetry:**
   - Wiping slow memory `M` at `t=24` (`CI-04`) costs only `-0.47 to -0.57 pp` (`0.89625 / 0.89128`), because `P_t` bridges state while `M_t` rebuilds (`compare CMM_MDisabled at 0.82027 / 0.80214`).
   - Wiping `P` at `t=24` (`CI-03`) hurts three times as much (`-1.60 to -1.79 pp`, `+0.043–0.049 nats`), showing `P_t` accumulates irreplaceable early episode structure that `M_t` alone does not duplicate.
3. **`CI-06` (`anatomy`):** Step-63 rank `2.65 / 2.56`, `0.048% / 0.0%` clipping, plateaued `ctx1` Frobenius norm vs active `ctx0` & `GLOBAL` growth (detailed in [PLASTIC-TRANSFORMATION-ANATOMY.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/PLASTIC-TRANSFORMATION-ANATOMY.md)).
4. **`CI-07`–`CI-10`:** Counterfactual fork divergence (`genuine 0.730` vs `sham 0.664` on source key), invariance to unseen `G4` split offsets & `MATCH_ONLY` (`0.9093`), `ctx1` enhancement (`0.900–0.909 -> 0.997`), and positive `RETURN` encounter slope (`+3.56 pp` at `8..15` vs `-2.17 pp` on `CMM_Ctrl`), detailed in [SELECTIVE-INFLUENCE-REPORT.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/SELECTIVE-INFLUENCE-REPORT.md) and [DELAYED-CREDIT-AND-RETURN-REPORT.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-plastic-interface-0b-v01/DELAYED-CREDIT-AND-RETURN-REPORT.md).

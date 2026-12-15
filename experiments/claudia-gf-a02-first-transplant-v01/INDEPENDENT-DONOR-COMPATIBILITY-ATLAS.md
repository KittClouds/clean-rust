# INDEPENDENT-DONOR-COMPATIBILITY-ATLAS · `CLAUDIA-GF-A02 · CS-02`

**Authoritative Sources:** `gate_cs00_report.json` (`TPv2`/`TPv3` native parity), `cs01_cs02_results.json` (`T0` & diagnostic ablation).  
**Recipient Frozen:** `E1_TPToRGCN` `ORG-02 -> ORG-03` (`1,074,446` frozen parameters).

---

## 1. Independent Donor Verification (`Exp 00` / `CS-02 §7.1`)

Both standalone donors extracted their `4,537`-parameter active composer slices (`+ 364` unused `gate_summary_net` = `4,901` keys) with `0.000000` max tensor diff against full checkpoints across `(T_reach, T_cont, M1_up)`:

| Model | Standalone `DEV_IN` | `DEV_DEPTH` | `DEV_SIZE` | `ms/root` | Logit Scale / Caps |
|---|---|---|---|---|---|
| Native `E1` (`S0`, `R=2`) | 0.9922 | 1.0000 | 1.0000 | 7.61 | `1.0x`, `0.5+sp / 1.0+sp` |
| Standalone `TPv2` (`R=6`) | 0.9668 | 0.9648 | 1.0000 | 3.81 / 3.53 | `1.0x`, `0.5+sp / 1.0+sp` |
| Standalone `TPv3` (`R=6`) | 0.9756 | 1.0000 | 1.0000 | 4.14 / 3.78 | `2.0x`, `1.5+sp / 4.0+sp` |

---

## 2. Direct Frozen Transplantation (`T0`) into `E1` `ORG-02 -> ORG-03`

| Arm (`T0` unless noted) | `DEV_IN` | `DEV_DEPTH` | `DEV_SIZE` | `DEV_IN` Delta & 95% CI vs `S0` | `DEPTH` Screen | `B1` | `ms/root` (`DEV_IN`) |
|---|---|---|---|---|---|---|---|
| **`DONOR_TPV2_R2_T0`** | **0.9893** | **1.0000** | **1.0000** | `-0.29 [-0.68, +0.10]` (`WITHIN`) | `WITHIN (0.0 pp)` | 0.9570 | 7.66 |
| **`DONOR_TPV2_R6_T0`** | **0.9893** | **1.0000** | **1.0000** | `-0.29 [-0.68, +0.10]` (`WITHIN`) | `WITHIN (0.0 pp)` | 0.9570 | 8.81 |
| **`DONOR_TPV3_R2_T0_native`** | **0.9883** | **1.0000** | **1.0000** | `-0.39 [-0.88, 0.00]` (`WITHIN`) | `WITHIN (0.0 pp)` | 0.9531 | 7.80 |
| **`DONOR_TPV3_R6_T0_native`** | 0.9863 | 0.9961 | 0.9922 | `-0.59 [-1.17, -0.10]` (`WITHIN`) | `UNCERTAIN [-1.17, 0.00]` | 0.9531 | 8.82 |
| `TPV2_R6_probe_rot1` | 0.9893 | — | — | `-0.29 [-0.68, +0.10]` (`WITHIN`) | — | — | — |
| `TPV2_R6_probe_rot2` | 0.9883 | — | — | `-0.39 [-0.88, 0.00]` (`WITHIN`) | — | — | — |
| `TPV3_R6_probe_rot1/2` | 0.9863 | — | — | `-0.59 [-1.17, -0.10]` (`WITHIN`) | — | — | — |
| **`DIAGNOSTIC_ONLY_TPV3_1x_E1Caps_R6`** | 0.9883 | **1.0000** | **1.0000** | `-0.39 [-0.88, 0.00]` (`WITHIN`) | `WITHIN (0.0 pp)` | 0.9531 | 8.43 |

---

## 3. Failure Anatomy & Horizon/Cost Findings (`CS-02 §7.2 – §7.4`)

1. **Both independent donors exceed standalone accuracy inside `E1`:** Frozen `E1` `ORG-02 -> ORG-03` composes with `DONOR_TPV2` (`0.9893 IN`, `1.0000 D, S`) vs standalone `TPv2` (`0.9668 IN`, `0.9648 D`), and with `DONOR_TPV3` (`0.9883` at `R=2`) vs standalone `TPv3` (`0.9756`).
2. **Residual errors localize strictly to `B1_COMPLETENESS` (`0.953–0.957` vs `0.9688`), zero loss in `B2`/`B4` (`1.0000`):** Every transplanted `T0` arm preserves `B2_ROLE_BINDING = 1.0000` and `B4_REVISION = 1.0000`, with `0` tied logits (`NC-A04`).
3. **Diagnostic localization of `TPv3 R=6` mild regression (`0.9863 IN / 0.9961 D / 0.9922 S`):** Clamping `TPv3`'s `2x` logits and raised caps (`1.5+sp / 4.0+sp`) back to `1x / (0.5+sp / 1.0+sp)` (`DIAGNOSTIC_ONLY_TPV3_1x_E1Caps_R6`) immediately restores `DEV_EXTRAP_DEPTH = 1.0000` and `DEV_EXTRAP_SIZE = 1.0000`. Thus the native `TPv3 R=6` `T0` gap is **activation-scale & gate-sharpness mismatch**, NOT missing donor information (`c_max_out` std rises to `0.2699` vs `0.1995` native).
4. **Why random permutation probes barely moved `T0` (`CS05` precursor):** Channels `0..3` exhibit heavy first-mode redundancy (`CS-03` singular spectra), and symmetric `s_r_sat`/`s_c_sat` maxes remain permutation-invariant.
5. **Horizon vs Compute Cost (`§7.2`):** Moving from `R=2` (`7.66–7.80 ms/root`) to `R=6` (`8.81–8.82 ms/root`) adds `~1.0–1.15 ms/root` CPU overhead (`+13–15%` end-to-end) without improving `DEV_IN` `T0` compatibility.

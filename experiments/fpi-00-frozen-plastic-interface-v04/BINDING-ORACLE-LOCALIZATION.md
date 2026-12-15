# BINDING-ORACLE-LOCALIZATION · `fpi-00-frozen-plastic-interface-v04`

Diagnostic interventions (`D0`–`D5`) isolating one computational seam at a time. Only `D0` receives operational acquisition credit; `D1`–`D5` remain strictly diagnostic.

## 1. Selected Architecture `R4_dual_s20261203` on Untouched `DEV_B_CONFIRM`

| Rung | Intervention | `corr_3cls` (`[CI95]`) | `match_rec` | `swap_rec` | `mismatch_rec` | `bin_swap` | `exact_obs_addr` | `exact_qry_addr` | `exact_full_rec` | `rep_ambig` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`D0`** | **Native predicted spans & roles** | **`0.7167`** `[0.667, 0.767]` | `0.6500` | **`0.5000`** | `1.0000` | **`0.7042`** | `0.5989` | `0.9555` | `0.6351` | `0.4583` |
| **`D1`** | **Gold `Observation` unordered spans** | **`0.8833`** `[0.856, 0.911]` | `0.8917` | **`0.7583`** | `1.0000` | `0.8250` | `0.8579` | `0.9555` | `0.8420` | **`0.9583`** |
| **`D2`** | **Gold `Query` unordered spans** | `0.7167` `[0.667, 0.767]` | `0.6500` | `0.5000` | `1.0000` | `0.7042` | `0.5989` | **`0.9943`** | `0.6710` | `0.4583` |
| **`D3`** | **Gold unordered `Obs + Qry` spans** | `0.8833` `[0.856, 0.911]` | `0.8917` | `0.7583` | `1.0000` | `0.8250` | `0.8579` | `0.9943` | `0.8779` | `0.9583` |
| **`D4`** | **Gold role assignments (`E` matrix exact)** | **`1.0000`** `[1.000, 1.000]` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` |
| **`D5`** | **Complete public grammar ceiling** | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` |

## 2. Exact Seam Localization

1. **Query acquisition (`D2 - D0`) is NOT the bottleneck:** Native `D0` already localizes `Query` context (`98.89%`) and entity (`95.42%`) cleanly (`exact_qry_addr = 0.9555`); replacing query spans with gold (`D2`) changes `corr_3cls` by **`+0.0000`**.
2. **Observation operand span localization (`D1 - D0`) is the PRIMARY failure (`+16.67 pp` `corr_3cls`, `+25.83 pp` `swap_recall`, `+50.00 pp` `rep_ambig`):** On unseen confirmation syntaxes (`BC_C6`: `"Per audit log , ... governs ..."` `loc_obs = 0.1000`; `BC_C8`: `"Subject ... @ Domain ..."` `loc_obs = 0.1500`; `BC_C5`: `loc_obs = 0.3500`), the frozen `L14+L15` span pointer mislocalizes observation spans (`59.89%` overall observed address accuracy).
3. **Ordered relational routing (`D4 - D3`) is the SECONDARY failure (`+11.67 pp` `corr_3cls`, `+24.17 pp` `swap_recall`):** Even when both unordered operand spans are given cleanly (`D3`), `R4`'s antisymmetric router (`obs` `86.0%` role accuracy) flips `14.0%` of role orientations on unseen syntax clauses.
4. **Canonical `E` matrix & record assembly (`D4 = 1.0000`):** Exact canonical BPE equality over correctly oriented spans operates with **`100.00%`** fidelity (`0` wrong-query writes).

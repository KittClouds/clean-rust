# CA-4 Phase P7.2 & P7.3 · Complete Teaching Resource Accounting & Amortization (`G9`)

- **Gate G9:** `PASS`

## 1. Full 12-Component Mean Resource Vectors at `N = 128` (Before Scalar Combination)

| Regime | Cal Upd | Cal Reads | Cal Resets | Wire Bytes | Revals | Invals | Break-Even `N*` (`V=1`) |
|---|---:|---:|---:|---:|---:|---:|---|
| `Regime_A_favorable_k30_s01` | 4.0 | 16.0 | 5.0 | 1030 | 0.0 | 0.0 | `16` |
| `Regime_B_moderate_k10_s1` | 4.0 | 16.0 | 5.0 | 1032 | 0.0 | 0.0 | `32` |
| `Regime_C_drift_refresh_k30` | 29.0 | 115.9 | 36.2 | 7457 | 112.7 | 6.2 | `16` |
| `Regime_D_no_breakeven_iso_or_highnoise` | 4.0 | 16.0 | 5.0 | 1034 | 0.0 | 0.0 | `No break-even (<=128)` |

## 2. Amortization Curves Across `N in {1, 2, 4, 8, 16, 32, 64, 128}`

| Regime | `N` | Cumulative MSE Saved | Total Cost (`u`) | Net Benefit (`V=1`) |
|---|---:|---:|---:|---:|
| `Regime_A_favorable_k30_s01` | 1 | +1.4908 | 10.75 | -9.2592 |
| `Regime_A_favorable_k30_s01` | 2 | +2.7960 | 10.75 | -7.9540 |
| `Regime_A_favorable_k30_s01` | 4 | +4.8581 | 10.75 | -5.8920 |
| `Regime_A_favorable_k30_s01` | 8 | +10.0854 | 10.75 | -0.6647 |
| `Regime_A_favorable_k30_s01` | 16 | +21.3359 | 10.75 | +10.5859 |
| `Regime_A_favorable_k30_s01` | 32 | +42.1308 | 10.75 | +31.3808 |
| `Regime_A_favorable_k30_s01` | 64 | +82.9900 | 10.75 | +72.2399 |
| `Regime_A_favorable_k30_s01` | 128 | +168.0109 | 10.75 | +157.2608 |
| `Regime_B_moderate_k10_s1` | 1 | +0.4994 | 10.75 | -10.2507 |
| `Regime_B_moderate_k10_s1` | 2 | +0.8705 | 10.75 | -9.8796 |
| `Regime_B_moderate_k10_s1` | 4 | +1.6799 | 10.75 | -9.0702 |
| `Regime_B_moderate_k10_s1` | 8 | +3.1997 | 10.75 | -7.5503 |
| `Regime_B_moderate_k10_s1` | 16 | +7.3132 | 10.75 | -3.4369 |
| `Regime_B_moderate_k10_s1` | 32 | +14.8837 | 10.75 | +4.1336 |
| `Regime_B_moderate_k10_s1` | 64 | +29.8778 | 10.75 | +19.1277 |
| `Regime_B_moderate_k10_s1` | 128 | +59.6518 | 10.75 | +48.9018 |
| `Regime_C_drift_refresh_k30` | 1 | +1.1571 | 10.97 | -9.8096 |
| `Regime_C_drift_refresh_k30` | 2 | +2.1964 | 11.20 | -9.0015 |
| `Regime_C_drift_refresh_k30` | 4 | +4.6588 | 11.64 | -6.9808 |
| `Regime_C_drift_refresh_k30` | 8 | +9.1195 | 12.51 | -3.3868 |
| `Regime_C_drift_refresh_k30` | 16 | +19.0793 | 14.29 | +4.7917 |
| `Regime_C_drift_refresh_k30` | 32 | +35.6189 | 27.41 | +8.2105 |
| `Regime_C_drift_refresh_k30` | 64 | +70.4482 | 53.62 | +16.8272 |
| `Regime_C_drift_refresh_k30` | 128 | +136.8869 | 106.03 | +30.8553 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 1 | +0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 2 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 4 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 8 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 16 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 32 | +0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 64 | +0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 128 | +0.0000 | 10.75 | -10.7501 |

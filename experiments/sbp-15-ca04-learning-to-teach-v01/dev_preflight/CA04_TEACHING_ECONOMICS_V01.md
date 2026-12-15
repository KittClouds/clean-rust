# CA-4 Phase P7.2 & P7.3 · Complete Teaching Resource Accounting & Amortization (`G9`)

- **Gate G9:** `PASS`

## 1. Full 12-Component Mean Resource Vectors at `N = 128` (Before Scalar Combination)

| Regime | Cal Upd | Cal Reads | Cal Resets | Wire Bytes | Revals | Invals | Break-Even `N*` (`V=1`) |
|---|---:|---:|---:|---:|---:|---:|---|
| `Regime_A_favorable_k30_s01` | 4.0 | 16.0 | 5.0 | 1029 | 0.0 | 0.0 | `16` |
| `Regime_B_moderate_k10_s1` | 4.0 | 16.0 | 5.0 | 1032 | 0.0 | 0.0 | `32` |
| `Regime_C_drift_refresh_k30` | 28.9 | 115.7 | 36.2 | 7447 | 112.1 | 6.2 | `16` |
| `Regime_D_no_breakeven_iso_or_highnoise` | 4.0 | 16.0 | 5.0 | 1034 | 0.0 | 0.0 | `No break-even (<=128)` |

## 2. Amortization Curves Across `N in {1, 2, 4, 8, 16, 32, 64, 128}`

| Regime | `N` | Cumulative MSE Saved | Total Cost (`u`) | Net Benefit (`V=1`) |
|---|---:|---:|---:|---:|
| `Regime_A_favorable_k30_s01` | 1 | +1.0612 | 10.75 | -9.6888 |
| `Regime_A_favorable_k30_s01` | 2 | +1.8596 | 10.75 | -8.8905 |
| `Regime_A_favorable_k30_s01` | 4 | +4.0063 | 10.75 | -6.7437 |
| `Regime_A_favorable_k30_s01` | 8 | +8.8898 | 10.75 | -1.8603 |
| `Regime_A_favorable_k30_s01` | 16 | +19.3699 | 10.75 | +8.6199 |
| `Regime_A_favorable_k30_s01` | 32 | +39.0192 | 10.75 | +28.2691 |
| `Regime_A_favorable_k30_s01` | 64 | +76.1370 | 10.75 | +65.3870 |
| `Regime_A_favorable_k30_s01` | 128 | +153.7842 | 10.75 | +143.0341 |
| `Regime_B_moderate_k10_s1` | 1 | +0.3661 | 10.75 | -10.3839 |
| `Regime_B_moderate_k10_s1` | 2 | +0.7948 | 10.75 | -9.9553 |
| `Regime_B_moderate_k10_s1` | 4 | +1.5442 | 10.75 | -9.2058 |
| `Regime_B_moderate_k10_s1` | 8 | +3.2528 | 10.75 | -7.4973 |
| `Regime_B_moderate_k10_s1` | 16 | +6.5312 | 10.75 | -4.2189 |
| `Regime_B_moderate_k10_s1` | 32 | +13.4516 | 10.75 | +2.7015 |
| `Regime_B_moderate_k10_s1` | 64 | +27.4795 | 10.75 | +16.7294 |
| `Regime_B_moderate_k10_s1` | 128 | +54.2361 | 10.75 | +43.4860 |
| `Regime_C_drift_refresh_k30` | 1 | +1.0192 | 10.97 | -9.9497 |
| `Regime_C_drift_refresh_k30` | 2 | +2.5109 | 11.19 | -8.6787 |
| `Regime_C_drift_refresh_k30` | 4 | +5.0126 | 11.64 | -6.6229 |
| `Regime_C_drift_refresh_k30` | 8 | +10.6226 | 12.51 | -1.8857 |
| `Regime_C_drift_refresh_k30` | 16 | +20.7727 | 14.25 | +6.5185 |
| `Regime_C_drift_refresh_k30` | 32 | +38.0502 | 27.48 | +10.5709 |
| `Regime_C_drift_refresh_k30` | 64 | +68.2109 | 53.25 | +14.9607 |
| `Regime_C_drift_refresh_k30` | 128 | +131.8593 | 105.79 | +26.0652 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 1 | +0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 2 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 4 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 8 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 16 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 32 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 64 | -0.0000 | 10.75 | -10.7501 |
| `Regime_D_no_breakeven_iso_or_highnoise` | 128 | -0.0000 | 10.75 | -10.7501 |

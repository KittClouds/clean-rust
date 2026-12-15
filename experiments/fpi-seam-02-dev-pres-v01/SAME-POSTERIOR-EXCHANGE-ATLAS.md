# Same-Posterior Reciprocal Developmental Exchange Atlas (`Gates 09–14`)

This atlas documents reciprocal `(e_A, d_B)` exchange across all four `F16` (`e_dim=10, d_dim=16`) specimens (`F-KP` and `F-P` × seeds `20261204`, `20261205`) over `108 DEV_TUNE` groups (`27` rules × `4` schedules). By design, `F0` (`d_dim=0`) carries zero `d` state and does not participate in `d`-exchange.

## 1. Exact Posterior Equivalence & Metric Summary

All paired regimes `P0`, `P1`, `P2`, `P3`, and `r5` verified `histories_have_identical_posterior(H_A, H_B) == True` (`Omega(H_A) == Omega(H_B)` over `243` rules), while `P4_cross_post` pairs histories inducing strictly disjoint posteriors (`D_Q = 0.6698–0.7162`).

| Specimen | Regime | `D_e` mean | `D_d` mean | `D_Q` max81 | Near-`e` `n` | Native `new8` Acc | Swapped `(e_A, d_B)` Acc | `D_H` (res / red) | `D_H` 4-seq (mean / max) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `F-KP_s20261204` | `P0_clone` | `0.0000` | `0.0000` | `0.0000` | `108` | `0.9919` | `0.9919` | `0.0000 / 0.0000` | `0.0000 / 0.0000` |
| `F-KP_s20261204` | `P1_order` | `2.9451` | `1.1064` | `0.0581` | `4` | `0.9919` | `0.9919` | `0.0037 / 0.0432` | `0.0434 / 0.2076` |
| `F-KP_s20261204` | `P2_diff_red_ood6` | `5.2486` | `1.3345` | `0.2125` | `0` | `0.6400` | `0.6481` | `0.1211 / 0.0520` | `0.1403 / 0.7929` |
| `F-KP_s20261204` | `P3_perm_red_ood6` | `1.6800` | `0.4772` | `0.0640` | `13` | `0.6400` | `0.6354` | `0.0381 / 0.0176` | `0.0478 / 0.3741` |
| `F-KP_s20261204` | `P4_cross_post` | `8.5589` | `1.7792` | `0.6933` | `0` | `0.9919` | `0.9919` | `0.0054 / 0.0828` | `0.0831 / 0.2792` |
| `F-KP_s20261205` | `P0_clone` | `0.0000` | `0.0000` | `0.0000` | `108` | `1.0000` | `1.0000` | `0.0000 / 0.0000` | `0.0000 / 0.0000` |
| `F-KP_s20261205` | `P1_order` | `2.9226` | `1.3245` | `0.0930` | `0` | `1.0000` | `1.0000` | `0.0073 / 0.0587` | `0.0614 / 0.2561` |
| `F-KP_s20261205` | `P2_diff_red_ood6` | `5.0791` | `1.2015` | `0.2126` | `0` | `0.7083` | `0.7037` | `0.0915 / 0.0402` | `0.1063 / 0.5278` |
| `F-KP_s20261205` | `P3_perm_red_ood6` | `1.7779` | `0.4290` | `0.0573` | `18` | `0.7083` | `0.7222` | `0.0316 / 0.0137` | `0.0375 / 0.3093` |
| `F-KP_s20261205` | `P4_cross_post` | `9.3236` | `1.6700` | `0.7162` | `0` | `1.0000` | `0.9954` | `0.0130 / 0.0671` | `0.0741 / 0.6826` |
| `F-P_s20261204` | `P0_clone` | `0.0000` | `0.0000` | `0.0000` | `108` | `0.8183` | `0.8183` | `0.0000 / 0.0000` | `0.0000 / 0.0000` |
| `F-P_s20261204` | `P1_order` | `1.9039` | `1.4110` | `0.1126` | `0` | `0.8183` | `0.8160` | `0.0454 / 0.0502` | `0.0615 / 0.2748` |
| `F-P_s20261204` | `P2_diff_red_ood6` | `1.7988` | `1.0919` | `0.1068` | `11` | `0.8056` | `0.7998` | `0.0388 / 0.0401` | `0.0490 / 0.2806` |
| `F-P_s20261204` | `P3_perm_red_ood6` | `0.1586` | `0.1257` | `0.0086` | `98` | `0.8056` | `0.8044` | `0.0047 / 0.0051` | `0.0062 / 0.0488` |
| `F-P_s20261204` | `P4_cross_post` | `5.8423` | `3.0483` | `0.6698` | `0` | `0.8183` | `0.8102` | `0.1070 / 0.1013` | `0.1339 / 0.4436` |
| `F-P_s20261205` | `P0_clone` | `0.0000` | `0.0000` | `0.0000` | `108` | `0.8900` | `0.8900` | `0.0000 / 0.0000` | `0.0000 / 0.0000` |
| `F-P_s20261205` | `P1_order` | `2.0934` | `1.2547` | `0.1428` | `0` | `0.8900` | `0.8866` | `0.0323 / 0.0411` | `0.0463 / 0.2177` |
| `F-P_s20261205` | `P2_diff_red_ood6` | `1.8044` | `0.9766` | `0.1114` | `10` | `0.8426` | `0.8565` | `0.0333 / 0.0393` | `0.0477 / 0.2365` |
| `F-P_s20261205` | `P3_perm_red_ood6` | `0.1394` | `0.1194` | `0.0104` | `92` | `0.8426` | `0.8414` | `0.0048 / 0.0058` | `0.0065 / 0.0882` |
| `F-P_s20261205` | `P4_cross_post` | `6.2642` | `2.9909` | `0.6993` | `0` | `0.8900` | `0.8704` | `0.1020 / 0.0926` | `0.1279 / 0.3380` |

## 2. Structural Readings

1. **Swap invariance (`P1_order`) vs depth breakdown (`P2_diff_red_ood6`):** In `F-KP`, reordering the same 4 basis events (`P1_order`) shifts `e` (`D_e = 2.92–2.95`) and `d` (`D_d = 1.11–1.32`), yet swapping `d_B` leaves resolving accuracy untouched (`0.9919 -> 0.9919`, `1.0000 -> 1.0000`, `D_H_res = 0.0037–0.0073`) and shifts `P1_r5_order8` by `0.0000 / +0.0031`. Conversely, appending `2` redundant events (`P2_diff_red_ood6`, depth `6`) degrades *native* `F-KP` resolving accuracy sharply (`0.9919 -> 0.6400`, `1.0000 -> 0.7083`) while `F-P` stays stronger at depth `6` (`0.8056` and `0.8426`).
2. **Cross-posterior diagnostic (`P4_cross_post`):** Even when donor `d_B` originates from a disjoint posterior (`D_Q = 0.69–0.72`, `D_e = 5.84–9.32`), `F-KP` preserves resolving execution (`0.9919 -> 0.9919`, `1.0000 -> 0.9954`; `D_H_res = 0.0054–0.0130`), while `F-P` shifts more (`D_H_res = 0.1020–0.1070`, `0.8900 -> 0.8704`). Thus `(e_A, d_B)` compatibility in `F-KP` is overwhelmingly governed by `e_A` rather than posterior-specific `d_B` routing.

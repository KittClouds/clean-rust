# Rank-Conditioned Continuation & Developmental Sufficiency Atlas (`Gates 05, 07, 20`)

Evaluates matched `F0` (`d=0`, `48,451` params) vs frozen `F16` (`d=16`, `48,459` params) across `Canon_Basis_108`, `Strict_Lex_67`, `Strict_Arr_62`, and `108 DEV_TUNE` `H_4` continuation groups (`4,000`-replicate paired cluster-bootstrap CIs over `27` rules).

## 1. Static Geometry & `H_4` Continuation Performance (All 8 Specimens)

| Specimen | `Canon_Basis_108` Acc / CLL | `Strict_Lex_67` Acc | `Strict_Arr_62` Acc | `H4 D00` `det8` Acc / CLL | `H4 D00` `new8` Acc / CLL | `H4 D09_frozen` `new8` Acc | `D10` / `D11` `new8` Acc | Adv Screen vs Controls (`det_deterioration`) |
|---|---|---|---|---|---|---|---|---|
| `F-KP_s20261204` | `1.0000 / 0.0054` | `1.0000` | `1.0000` | `0.9919 / 0.0108` | `0.9919 / 0.0147` | `0.1481` | `0.3264 / 0.3542` | `PASS` |
| `F-KP_s20261205` | `1.0000 / 0.0099` | `1.0000` | `1.0000` | `1.0000 / 0.0017` | `1.0000 / 0.0129` | `0.1481` | `0.3264 / 0.3368` | `PASS` |
| **`F0-KP_s20261204`** | `0.9410 / 0.1619` | `0.9543` | `0.9325` | `1.0000 / 0.0115` | **`0.8426 / 0.4908`** | `0.1632` | `0.3264 / 0.3542` | `PASS` (`-0.0190`) |
| **`F0-KP_s20261205`** | **`1.0000 / 0.0078`** | **`1.0000`** | **`1.0000`** | **`1.0000 / 0.0006`** | **`0.9907 / 0.0318`** | `0.2222` | `0.3264 / 0.3368` | `PASS` (`-0.0197`) |
| `F-P_s20261204` | `0.8900 / 0.4311` | `0.9030` | `0.8327` | `0.9769 / 0.2701` | `0.8183 / 0.5356` | `0.1852` | `0.3264 / 0.3495` | `PASS` |
| `F-P_s20261205` | `0.9126 / 0.4247` | `0.9468` | `0.9254` | `0.9583 / 0.2573` | `0.8900 / 0.4005` | `0.2720` | `0.3264 / 0.3264` | `PASS` |
| **`F0-P_s20261204`** | `0.9456 / 0.3036` | `1.0000` | `0.9788` | `0.9931 / 0.1943` | **`0.9641 / 0.2851`** | `0.2176` | `0.3264 / 0.3495` | `PASS` (`+0.0280`) |
| **`F0-P_s20261205`** | `0.8819 / 0.3876` | `0.9282` | `0.9214` | `0.9074 / 0.2805` | `0.8484 / 0.4071` | `0.0822` | `0.3264 / 0.3264` | **`FAIL`** (`+0.1269`) |

## 2. Paired `F0 - F16` Non-Inferiority Tests (`4,000`-Rep Cluster Bootstrap)

Pre-specified NI margin: `H4_new8_acc >= -0.02`, `H4_new8_cll <= +0.02`, `H4_prev_det8_cll <= +0.02`.

| Comparison (`F0 - F16`) | `H4 new8` Acc Diff (`mean`, `[95% CI]`) | `H4 new8` CLL Diff (`mean`, `[95% CI]`) | `Canon108` Acc Diff | NI Verdict (`H4` / `Canon108`) |
|---|---|---|---|---|
| `F0-KP - F-KP (s20261204)` | `-0.1493 [-0.2789, -0.0382]` | `+0.4762 [+0.1560, +0.8923]` | `-0.0590 [-0.1210, -0.0133]` | `FAIL` / `FAIL` |
| `F0-KP - F-KP (s20261205)` | `-0.0093 [-0.0278, +0.0000]` | `+0.0189 [-0.0158, +0.0759]` | `+0.0000 [+0.0000, +0.0000]` | `FAIL` (upper CLL `0.0705 > 0.02`) / **`PASS`** |
| `F0-P - F-P (s20261204)` | **`+0.1458 [+0.0347, +0.2894]`** | **`-0.2504 [-0.3849, -0.1347]`** | `+0.0556 [-0.0237, +0.1354]` | **`PASS`** / **`PASS`** |
| `F0-P - F-P (s20261205)` | `-0.0417 [-0.1516, +0.0648]` | `+0.0066 [-0.0991, +0.1177]` | `-0.0307 [-0.1059, +0.0376]` | `FAIL` / `FAIL` |

## 3. Core Scientific Finding on Developmental Sufficiency (`F0` vs `F16`)

1. **Expressive capability vs optimization reliability:** `F0-KP_s20261205` reaches `1.0000` on `Canon_Basis_108`, `Strict_Lex_67`, and `Strict_Arr_62`, and `0.9907` on `H4 D00 new8`. Thus `d_dim = 0` (`e` alone inside recurrent `U`) *can express* step-by-step partial-constraint belief accumulation when training converges cleanly.
2. **However, `F0` fails matched NI across seeds (`1/4` `H4 NI PASS`, `2/4` `Canon108 NI PASS`):** `F0-KP_s20261204` drops `-14.93 pp` vs `F-KP`, and `F0-P_s20261205` deteriorates deterministic queries by `+0.1269` nat on `H4` (`F-KP` hits `0.9919–1.0000` on *both* seeds). Explicit `d_dim = 16` therefore serves primarily as a **training-stability / optimization buffer** rather than a post-acquisition swap controller.

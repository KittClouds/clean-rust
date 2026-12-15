# FPI-00 Stage 0B.2B-III-T0 — Donor-Function Directional Witness Atlas (`Pair Class B`, `Gate 07`)

Evaluated strictly on **operation-disagreement queries ($y_D(q) \neq y_R(q)$)** where donor and recipient learned conflicting authorized affine functions under identical frames ([T0-T5-MATCHED-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-transplantation-0b2biii-v01/T0-T5-MATCHED-RESULTS.json)).

## 1. Unconditional Bidirectional Exchange Results (`Q_disagree`)

| Specimen | Cohort (`Disagree Q`) | Arm | Donor Acc | Recip Acc | Neither | `p_D - p_R` Margin | Donor CLL | `TV vs T0` | Dir. Disp. Rate |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| **`s20261204`** | `Pair_K_Incompat` (`598 q`) | **`T3` Clean Donor `P`** | **`0.6405`** | `0.1722` | `0.1873` | **`+0.3123`** | **`0.7253`** | `0.4150` | **`80.27%`** |
| `s20261204` | `Pair_K_Incompat` (`598 q`) | `T0` Recip `P-only` | `0.1722` | `0.6405` | `0.1873` | `-0.3123` | `1.7316` | `0.0000` | `0.00%` |
| `s20261204` | `Pair_K_Incompat` (`598 q`) | `T1` Empty / `T5` `M-only` | `0.3378` | `0.3378` | `0.3244` | `0.0000` | `1.0986` | `0.2528` | `62.21%` |
| `s20261204` | `Pair_K_Incompat` (`598 q`) | `T4` Sham Donor `P` | `0.3227` | `0.3579` | `0.3194` | `-0.0001` | `1.0988` | `0.2528` | `62.21%` |
| `s20261204` | `Pair_K_Incompat` (`598 q`) | *Opt:* `T3 + Retain_hM` | `0.6271` | `0.1856` | `0.1873` | `+0.3004` | `0.7321` | `0.4076` | `78.76%` |
| **`s20261204`** | **`Pair_G_Incompat_Novel` (`300 q`)** | **`T3` Clean Donor `P`** | **`0.5133`** | `0.2167` | `0.2700` | **`+0.1616`** | **`0.9052`** | `0.2677` | **`54.67%`** |
| `s20261204` | `Pair_G_Incompat_Novel` (`300 q`) | `T0` Recip `P-only` | `0.2167` | `0.5133` | `0.2700` | `-0.1616` | `1.4530` | `0.0000` | `0.00%` |
| `s20261204` | `Pair_G_Incompat_Novel` (`300 q`) | `T4` Sham Donor `P` | `0.3133` | `0.3067` | `0.3800` | `-0.0003` | `1.0990` | `0.1717` | `52.00%` |
| **`s20261205`** | `Pair_K_Incompat` (`598 q`) | **`T3` Clean Donor `P`** | **`0.5518`** | `0.2341` | `0.2140` | **`+0.2237`** | **`0.8293`** | `0.3200` | **`67.56%`** |
| `s20261205` | `Pair_K_Incompat` (`598 q`) | `T4` Sham Donor `P` | `0.3043` | `0.3294` | `0.3662` | `-0.0014` | `1.1026` | `0.1845` | `55.52%` |
| **`s20261205`** | **`Pair_G_Incompat_Novel` (`300 q`)** | **`T3` Clean Donor `P`** | **`0.6133`** | `0.1933` | `0.1933` | **`+0.2909`** | **`0.7404`** | `0.3880` | **`79.33%`** |
| `s20261205` | `Pair_G_Incompat_Novel` (`300 q`) | `T0` Recip `P-only` | `0.1933` | `0.6133` | `0.1933` | `-0.2909` | `1.6787` | `0.0000` | `0.00%` |
| `s20261205` | `Pair_G_Incompat_Novel` (`300 q`) | `T4` Sham Donor `P` | `0.3300` | `0.3367` | `0.3333` | `-0.0021` | `1.1088` | `0.2278` | `60.67%` |
| `s20261205` | `Pair_G_Incompat_Novel` (`300 q`) | *Opt:* `T3 + Retain_hM` | `0.6300` | `0.1867` | `0.1833` | `+0.2842` | `0.7429` | `0.3830` | `78.33%` |

*(Full `Pair_G_Incompat` `592 q`: `s20261204` `T3 = 0.5574`, margin `+0.2456`, CLL `0.8055`; `s20261205` `T3 = 0.5507`, margin `+0.2246`, CLL `0.8337`. Both forward & reverse directions succeed cleanly: `PK_Incompat fwd/rev = 0.6221/0.6589` & `0.5284/0.5753`; `PG_Incompat_Novel fwd/rev = 0.6133/0.4133` & `0.5533/0.6733`.)*

## 2. Rule-Clustered `4,000`-Replicate Bootstraps & Conditional Exact Subset

- **All Donor-Utility Screens PASS Across Both Seeds & All Three Incompat Cohorts:**
  - `Pair_K_Incompat`: `T3 - T4_Sham` = **`+0.3259 [+0.2338, +0.4184]`** (`s04`) and **`+0.2537 [+0.1583, +0.3532]`** (`s05`); `T3 - T1` = **`+0.3050` / `+0.2252`**; `margin` = **`+0.3188 [+0.2329, +0.4069]`** / **`+0.2234 [+0.1338, +0.3194]`**.
  - `Pair_G_Incompat`: `T3 - T4_Sham` = **`+0.2166 [+0.1006, +0.3370]`** (`s04`) and **`+0.2419 [+0.1493, +0.3366]`** (`s05`); `margin` = **`+0.2340` / `+0.2324`**.
  - `Pair_G_Incompat_Novel` (`14` clusters, `28` pairs): `T3 - T4_Sham` = **`+0.1895 [+0.0371, +0.3546]`** (`s04`) and **`+0.2984 [+0.1517, +0.4475]`** (`s05`); `CLL gain` = **`+0.1839` / `+0.3816` nats**; `margin` = **`+0.1543 [+0.0338, +0.2944]`** / **`+0.3002 [+0.1926, +0.4021]`**.
- **Secondary Conditional Donor-Exact Subset (`donor_joint_u_exact`):** On pairs where the donor originally recovered all 5 coefficients (`PK_Incompat`: `24/54` & `17/54`; `PG_Incompat_Novel`: `6/28` & `13/28`), transplanted **`T3` achieves `100.0%` (`1.0000`) donor accuracy, `0.0%` recipient accuracy, `+0.642 to +0.738` margin, and `97.3%–100%` directional displacement**, whereas `T4_Sham` drops to `26%–33%`.

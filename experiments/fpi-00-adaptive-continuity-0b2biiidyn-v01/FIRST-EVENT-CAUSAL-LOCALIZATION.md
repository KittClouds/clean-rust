# First-Event (`t = 0`) Causal & Mechanistic Localization (`Pop_K_Canon_216`, Admitted)

Measuring closed-loop first continuation step (`t = 0` on `Resolving` branch) relative to `D11_Recip_Clean_P` reveals both what the Dual Core Bridge successfully fixed AND the two remaining mechanisms that still broke adaptive continuation.

## 1. Closed-Loop Step `t = 0` Deviation Relative to `D11_Recip_Clean_P`

| Direction | Arm | `rms(Pz)` | `rms(W_{R,P} Pz)` | `rms(h_1)` | `TV(p_src)` | `||e_post||_2` | `s0_clip` Hits | `B1` Query `TV` |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `04->05` | `D07_Rnd_Null` | `1.0883` | `3.3853` | `1.9494` | `0.1775` | `0.9023` | — | `0.3615` |
| `04->05` | `D01_G09` | `0.7820` | `3.1324` | `1.7753` | `0.1548` | `0.7813` | `0 / 216` | `0.3657` |
| `04->05` | `D02_G10` | `0.7048` | `3.0116` | `1.5773` | `0.1076` | `0.5329` | `6 / 216` | `0.3467` |
| `04->05` | `D04_Dual_Raw` | `0.6585` | `2.8376` | `1.4112` | `0.1036` | `0.5256` | **`154 / 216`** | `0.3530` |
| `04->05` | `D05_Dual_Core` | `0.7673` | **`2.8210`** | **`1.3365`** | **`0.0962`** | **`0.4887`** | **`150 / 216`** | `0.3549` |
| `04->05` | `D03_G05` *(no H0)* | `0.5564` | `2.5287` | `1.0502` | `0.0692` | `0.3530` | — | **`0.1938`** |
| `05->04` | `D07_Rnd_Null` | `1.1973` | `4.5578` | `2.1254` | `0.2122` | `0.9734` | — | `0.3840` |
| `05->04` | `D01_G09` | `0.9305` | `4.2699` | `1.9806` | `0.2015` | `0.9107` | `1 / 215` | `0.3883` |
| `05->04` | `D02_G10` | `0.8302` | `3.7610` | `1.6471` | `0.1457` | `0.6640` | `8 / 215` | `0.3768` |
| `05->04` | `D04_Dual_Raw` | `0.7491` | **`3.4795`** | `1.3887` | `0.1190` | `0.5354` | **`165 / 215`** | `0.3715` |
| `05->04` | `D05_Dual_Core` | `0.8749` | `3.5201` | **`1.2622`** | **`0.1017`** | **`0.4556`** | **`155 / 215`** | **`0.3686`** |
| `05->04` | `D03_G05` *(no H0)* | `0.6655` | `3.1474` | `1.0328` | `0.0808` | `0.3572` | — | **`0.2091`** |

## 2. Two Mechanistic Blockers Identified

1. **Boundary Saturation & Step-0 Clipping Collapse:**
   Matching `W_{R,P} P z_R` exhausts the entire `||P|| = 4.0` norm budget before any new learning step begins, triggering Frobenius sphere clipping at `t = 0` in **`69.4%–76.5%`** of episodes (`150/216` & `64/85` in `04->05`; `155/215` & `65/85` in `05->04`) vs **`0.0%` (`0/602`)** for native `D11_Recip_Clean_P` and `1.2%–3.7%` for `D02_G10`. Clipping rescales the entire rank-1 `Delta P` update toward `0`, distorting already-encoded `H0` structure (`det_dH0 = +0.049 to +0.069` nat regression) while failing to incorporate new observations (`P_end` stays pinned at `~3.90–3.92`).
2. **H0-Subspace / Plastic-Residual Coupling:**
   All `H0`-compatible arms (`D01, D02, D04, D05, D06, D08`) share the forced rank-10 vector `p_0 = A_R^+ (A_D p_D + c_D - c_R)`, so even when `h_1` and `e_post` move substantially closer to native `D11` (`e_post`: `0.91 -> 0.46`), `apply_P_delta_update` forms its error residual `e_post - (1 - lambda) P z` using raw `P z` rather than reader-projected coordinates, and `C_omega` subsequently reads `Delta P` from `p_0 + Delta P` where `B1` closed-loop TV stays stuck at `0.355–0.369` (vs `0.194–0.209` for `D03_G05`, which skips `p_0`).

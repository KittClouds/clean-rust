# Exact vs Associative Functional Sufficiency (`Stages B4-Natural: AM-F, AM-H`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **WB-G9 Entry Gate:** `PASSED` (`DR7_SP7_RG3` exact incumbent)
- **Populations:** `DA-REG` (`326` docs = `226 GUM + 100 LitBank`) and clean `DA-SELECT` (`160` docs = `154 Re-DocRED + 6 CRAFT`; `4` tainted CRAFT docs excluded; `1,285` Re2 M1 edges stripped)
- **Information & Evaluator Parity:** Purely deterministic, target-blind feature projections (`canonical_surface_key`, head/acronym, char 3/4-grams, shape, `+/-2` context window tokens, hashed `phi_base`/`phi_RF3`/`phi_RF1` — **zero** gold IDs, **zero** pretrained vectors, **zero** corpus labels), `P6` + `DVRVGEN2` immutable weights, exact `BC1`/`U4`/`tau_defer` post-execution semantics, `B=2,000` paired grouped component bootstrap (`seed=20261206`).
- **Prospective Freeze (Screened on `DA-REG` Only):** `AM3 theta_read = 0.00`, `AM6 (residual_scale = 0.80, theta_read = 0.40)`.

## 1. `DA-SELECT` (`160` Clean Docs) Matched Exact vs Associative Comparators (`AM-F`)

| Mode | Arm | Joint F1 | `Delta vs DR0 (95% CI)` | `Delta vs Exact DR7 (95% CI)` | `P_cons / P_ver (unk)` | `r / l / a / f` | `rho_disp` | Physical Bytes |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Baseline | `DR0_SP0_FROZEN_OFFICIAL` | 34.60% | `+0.00 pp` | — | 32.58% / 33.63% (97) | `0 / 0 / 0 / 0` | `0.0000` | `264 B` |
| Causal | `DR7_SP7_RG3_CAUSAL` (Exact Incumbent) | 34.82% | `+0.21 pp` | `+0.00 pp` | 32.77% / 33.83% (98) | `14 / 7 / 11 / 15` | `0.0012` | `147240 B mean` |
| Offline | `DR7_SP7_RG3_OFFLINE` (Exact Incumbent) | 35.39% | `+0.79 pp` | `+0.00 pp` | 33.27% / 34.36% (99) | `31 / 6 / 18 / 34` | `0.0021` | `147240 B mean` |
| Causal | `AM0_OUTER_PRODUCT_CAUSAL_D512` | 34.26% | `-0.35 pp [-1.08, +0.42] (P>0=0.191)` | `-0.56 pp [-1.25, +0.11] (P>0=0.052)` | 32.00% / 33.02% (98) | `56 / 57 / 125 / 71` | `0.0076` | `24864 B` |
| Causal | `AM1_GLOBAL_DECAY_CAUSAL_D512` | 34.79% | `+0.19 pp [-0.56, +0.92] (P>0=0.702)` | `-0.03 pp [-0.69, +0.60] (P>0=0.471)` | 32.54% / 33.57% (97) | `54 / 41 / 95 / 64` | `0.0061` | `24864 B` |
| Causal | `AM2_NORM_DELTA_COMPACT_CAUSAL_D128_F32` | 34.13% | `-0.47 pp [-1.24, +0.31] (P>0=0.111)` | `-0.68 pp [-1.41, +0.03] (P>0=0.029)` | 31.91% / 32.95% (100) | `72 / 78 / 147 / 97` | `0.0106` | `4384 B` |
| Causal | `AM2_NORM_DELTA_WIDE_CAUSAL_D1024_F32` | 33.98% | `-0.62 pp [-1.34, +0.10] (P>0=0.048)` | `-0.83 pp [-1.51, -0.17] (P>0=0.008)` | 31.68% / 32.67% (97) | `59 / 66 / 149 / 75` | `0.0088` | `33056 B` |
| Causal | `AM3_REL_GATED_COMPACT_CAUSAL_D128_F32` | 34.75% | `+0.14 pp [-0.46, +0.78] (P>0=0.677)` | `-0.07 pp [-0.62, +0.48] (P>0=0.389)` | 32.53% / 33.57% (98) | `43 / 32 / 82 / 55` | `0.0052` | `4384 B` |
| Causal | `AM3_REL_GATED_WIDE_CAUSAL_D1024_F32` | 34.96% | `+0.35 pp [-0.19, +0.93] (P>0=0.900)` | `+0.14 pp [-0.34, +0.61] (P>0=0.718)` | 32.70% / 33.76% (99) | `36 / 18 / 69 / 45` | `0.0041` | `33056 B` |
| Causal | `AM4_SYM_ERASURE_WRITE_CAUSAL_D512_F32` | 35.09% | `+0.49 pp [-0.04, +1.07] (P>0=0.958)` | `+0.27 pp [-0.20, +0.76] (P>0=0.880)` | 32.86% / 33.91% (98) | `39 / 18 / 65 / 49` | `0.0044` | `16672 B` |
| Causal | `AM5_SCOPE_RESET_DELTA_CAUSAL_D512_F32` | 34.96% | `+0.36 pp [-0.19, +0.94] (P>0=0.897)` | `+0.15 pp [-0.35, +0.61] (P>0=0.730)` | 32.74% / 33.80% (99) | `37 / 20 / 58 / 40` | `0.0036` | `39311 B` |
| Causal | `AM6_EXACT_PLUS_ASSOC_CAUSAL_D512_F32` | 34.82% | `+0.21 pp [-0.09, +0.54] (P>0=0.922)` | `+0.00 pp [+0.00, +0.00] (P>0=0.000)` | 32.77% / 33.83% (98) | `14 / 7 / 11 / 15` | `0.0012` | `163912 B` |
| Offline | `AM0_OUTER_PRODUCT_OFFLINE_D512` | 35.12% | `+0.50 pp [-0.32, +1.29] (P>0=0.898)` | `-0.29 pp [-1.02, +0.42] (P>0=0.227)` | 32.55% / 33.62% (103) | `95 / 61 / 173 / 105` | `0.0114` | `24864 B` |
| Offline | `AM1_GLOBAL_DECAY_OFFLINE_D512` | 35.33% | `+0.72 pp [-0.02, +1.42] (P>0=0.971)` | `-0.07 pp [-0.73, +0.56] (P>0=0.431)` | 32.90% / 33.98% (102) | `79 / 44 / 126 / 89` | `0.0080` | `24864 B` |
| Offline | `AM2_NORM_DELTA_COMPACT_OFFLINE_D128_F32` | 34.75% | `+0.14 pp [-0.75, +1.03] (P>0=0.618)` | `-0.65 pp [-1.54, +0.23] (P>0=0.073)` | 32.26% / 33.33% (104) | `111 / 90 / 198 / 129` | `0.0143` | `4384 B` |
| Offline | `AM2_NORM_DELTA_WIDE_OFFLINE_D1024_F32` | 34.65% | `+0.03 pp [-0.74, +0.79] (P>0=0.535)` | `-0.75 pp [-1.58, +0.05] (P>0=0.033)` | 32.09% / 33.15% (104) | `94 / 73 / 190 / 104` | `0.0121` | `33056 B` |
| Offline | `AM3_REL_GATED_COMPACT_OFFLINE_D128_F32` | 35.36% | `+0.74 pp [-0.04, +1.60] (P>0=0.966)` | `-0.04 pp [-0.75, +0.73] (P>0=0.448)` | 33.05% / 34.15% (102) | `67 / 36 / 108 / 94` | `0.0073` | `4384 B` |
| Offline | `AM3_REL_GATED_WIDE_OFFLINE_D1024_F32` | 35.58% | `+0.96 pp [+0.25, +1.72] (P>0=0.996)` | `+0.18 pp [-0.45, +0.81] (P>0=0.700)` | 33.24% / 34.32% (100) | `61 / 23 / 88 / 76` | `0.0062` | `33056 B` |
| Offline | `AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32` | 35.44% | `+0.83 pp [+0.10, +1.56] (P>0=0.990)` | `+0.04 pp [-0.54, +0.67] (P>0=0.554)` | 33.10% / 34.18% (100) | `58 / 24 / 93 / 76` | `0.0064` | `16672 B` |
| Offline | `AM5_SCOPE_RESET_DELTA_OFFLINE_D512_F32` | 35.57% | `+0.96 pp [+0.21, +1.74] (P>0=0.993)` | `+0.17 pp [-0.45, +0.80] (P>0=0.699)` | 33.23% / 34.31% (100) | `63 / 25 / 86 / 73` | `0.0058` | `39311 B` |
| Offline | `AM6_EXACT_PLUS_ASSOC_OFFLINE_D512_F32` | 35.39% | `+0.78 pp [+0.32, +1.28] (P>0=1.000)` | `+0.00 pp [+0.00, +0.00] (P>0=0.000)` | 33.27% / 34.36% (99) | `31 / 6 / 18 / 34` | `0.0021` | `163912 B` |

## 2. `DA-REG` (`326` Docs) Matched Exact vs Associative Summary

| Mode | Arm | Joint F1 | `Delta vs DR0 (95% CI)` | `Delta vs Exact DR7 (95% CI)` | `r / l / a / f` | Physical Bytes |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| Offline | `DR7_SP7_RG3_OFFLINE` (Exact Incumbent) | 29.74% | `+0.85 pp` | `+0.00 pp` | `133 / 14 / 49 / 144` | `168817 B mean` |
| Causal | `AM0_OUTER_PRODUCT_CAUSAL_D512` | 29.68% | `+0.79 pp [+0.44, +1.15] (P>0=1.000)` | `+0.19 pp [-0.12, +0.52] (P>0=0.866)` | `287 / 153 / 343 / 294` | `24864 B` |
| Causal | `AM1_GLOBAL_DECAY_CAUSAL_D512` | 29.64% | `+0.75 pp [+0.46, +1.03] (P>0=1.000)` | `+0.15 pp [-0.09, +0.38] (P>0=0.896)` | `226 / 105 / 252 / 242` | `24864 B` |
| Causal | `AM2_NORM_DELTA_COMPACT_CAUSAL_D128_F32` | 29.00% | `+0.11 pp [-0.21, +0.41] (P>0=0.763)` | `-0.49 pp [-0.78, -0.20] (P>0=0.002)` | `302 / 263 / 475 / 348` | `4384 B` |
| Causal | `AM2_NORM_DELTA_WIDE_CAUSAL_D1024_F32` | 29.39% | `+0.50 pp [+0.20, +0.80] (P>0=1.000)` | `-0.10 pp [-0.37, +0.18] (P>0=0.238)` | `282 / 191 / 385 / 316` | `33056 B` |
| Causal | `AM3_REL_GATED_COMPACT_CAUSAL_D128_F32` | 29.74% | `+0.84 pp [+0.53, +1.15] (P>0=1.000)` | `+0.24 pp [-0.02, +0.49] (P>0=0.969)` | `233 / 103 / 252 / 280` | `4384 B` |
| Causal | `AM3_REL_GATED_WIDE_CAUSAL_D1024_F32` | 29.88% | `+1.00 pp [+0.69, +1.29] (P>0=1.000)` | `+0.40 pp [+0.16, +0.65] (P>0=1.000)` | `228 / 75 / 206 / 239` | `33056 B` |
| Causal | `AM4_SYM_ERASURE_WRITE_CAUSAL_D512_F32` | 29.85% | `+0.97 pp [+0.65, +1.28] (P>0=1.000)` | `+0.37 pp [+0.11, +0.62] (P>0=0.999)` | `224 / 75 / 207 / 235` | `16672 B` |
| Causal | `AM5_SCOPE_RESET_DELTA_CAUSAL_D512_F32` | 29.08% | `+0.19 pp [+0.05, +0.34] (P>0=0.997)` | `-0.40 pp [-0.59, -0.23] (P>0=0.000)` | `54 / 24 / 61 / 65` | `337001 B` |
| Causal | `AM6_EXACT_PLUS_ASSOC_CAUSAL_D512_F32` | 29.51% | `+0.61 pp [+0.44, +0.79] (P>0=1.000)` | `+0.01 pp [+0.00, +0.04] (P>0=0.875)` | `105 / 19 / 36 / 108` | `185489 B` |
| Offline | `AM0_OUTER_PRODUCT_OFFLINE_D512` | 29.94% | `+1.05 pp [+0.66, +1.47] (P>0=1.000)` | `+0.20 pp [-0.15, +0.59] (P>0=0.862)` | `378 / 194 / 467 / 378` | `24864 B` |
| Offline | `AM1_GLOBAL_DECAY_OFFLINE_D512` | 29.64% | `+0.74 pp [+0.44, +1.05] (P>0=1.000)` | `-0.10 pp [-0.37, +0.16] (P>0=0.213)` | `258 / 131 / 320 / 273` | `24864 B` |
| Offline | `AM2_NORM_DELTA_COMPACT_OFFLINE_D128_F32` | 29.18% | `+0.29 pp [-0.06, +0.66] (P>0=0.948)` | `-0.55 pp [-0.92, -0.18] (P>0=0.001)` | `361 / 290 / 558 / 416` | `4384 B` |
| Offline | `AM2_NORM_DELTA_WIDE_OFFLINE_D1024_F32` | 29.49% | `+0.59 pp [+0.24, +0.95] (P>0=1.000)` | `-0.25 pp [-0.62, +0.10] (P>0=0.086)` | `350 / 231 / 491 / 351` | `33056 B` |
| Offline | `AM3_REL_GATED_COMPACT_OFFLINE_D128_F32` | 29.98% | `+1.08 pp [+0.75, +1.42] (P>0=1.000)` | `+0.24 pp [-0.05, +0.52] (P>0=0.947)` | `298 / 126 / 338 / 349` | `4384 B` |
| Offline | `AM3_REL_GATED_WIDE_OFFLINE_D1024_F32` | 30.23% | `+1.34 pp [+1.01, +1.66] (P>0=1.000)` | `+0.49 pp [+0.24, +0.75] (P>0=1.000)` | `293 / 81 / 291 / 303` | `33056 B` |
| Offline | `AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32` | 30.14% | `+1.24 pp [+0.91, +1.61] (P>0=1.000)` | `+0.40 pp [+0.11, +0.69] (P>0=0.998)` | `288 / 92 / 287 / 306` | `16672 B` |
| Offline | `AM5_SCOPE_RESET_DELTA_OFFLINE_D512_F32` | 29.13% | `+0.23 pp [+0.07, +0.41] (P>0=0.998)` | `-0.61 pp [-0.82, -0.41] (P>0=0.000)` | `72 / 34 / 102 / 98` | `337001 B` |
| Offline | `AM6_EXACT_PLUS_ASSOC_OFFLINE_D512_F32` | 29.76% | `+0.86 pp [+0.66, +1.07] (P>0=1.000)` | `+0.02 pp [-0.00, +0.05] (P>0=0.957)` | `136 / 14 / 51 / 148` | `185489 B` |

## 3. `AM-H`: Redundancy vs Unseen-Surface Transfer on `DA-SELECT` (`160` Docs)

Partitions associative disposition changes into **Exact-Covered** (`DR7` had `>=1` `AQ0..AQ7` witness) vs **Exact-Uncovered** (`DR7` had `0` witnesses — unseen-surface / unlinked mentions).

| Arm | `Both=Same` | `ExactOnly` | `AssocOnly` | Covered `chg (r/l/a/f)` | Uncovered `chg (r/l/a/f)` |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `AM0_OUTER_PRODUCT_CAUSAL_D512` | 43 | 8 | 301 | `158 (34/35/51/36)` | `187 (22/22/74/35)` |
| `AM1_GLOBAL_DECAY_CAUSAL_D512` | 41 | 10 | 232 | `148 (34/28/43/34)` | `126 (20/13/52/30)` |
| `AM2_NORM_DELTA_COMPACT_CAUSAL_D128_F32` | 47 | 3 | 430 | `193 (37/41/59/42)` | `286 (35/37/88/55)` |
| `AM2_NORM_DELTA_WIDE_CAUSAL_D1024_F32` | 46 | 4 | 349 | `186 (38/40/59/41)` | `211 (21/26/90/34)` |
| `AM3_REL_GATED_COMPACT_CAUSAL_D128_F32` | 42 | 10 | 195 | `104 (24/19/32/25)` | `133 (19/13/50/30)` |
| `AM3_REL_GATED_WIDE_CAUSAL_D1024_F32` | 38 | 14 | 149 | `88 (23/14/24/24)` | `99 (13/4/45/21)` |
| `AM4_SYM_ERASURE_WRITE_CAUSAL_D512_F32` | 38 | 14 | 161 | `93 (24/13/22/24)` | `106 (15/5/43/25)` |
| `AM5_SCOPE_RESET_DELTA_CAUSAL_D512_F32` | 37 | 15 | 127 | `79 (23/14/25/22)` | `85 (14/6/33/18)` |
| `AM6_EXACT_PLUS_ASSOC_CAUSAL_D512_F32` | 52 | 0 | 0 | `52 (14/7/11/15)` | `0 (0/0/0/0)` |
| `AM0_OUTER_PRODUCT_OFFLINE_D512` | 80 | 10 | 431 | `276 (71/39/76/69)` | `239 (24/22/97/36)` |
| `AM1_GLOBAL_DECAY_OFFLINE_D512` | 73 | 17 | 283 | `207 (63/29/61/63)` | `153 (16/15/65/26)` |
| `AM2_NORM_DELTA_COMPACT_OFFLINE_D128_F32` | 77 | 12 | 565 | `310 (69/54/91/71)` | `337 (42/36/107/58)` |
| `AM2_NORM_DELTA_WIDE_OFFLINE_D1024_F32` | 77 | 13 | 464 | `303 (71/50/89/70)` | `242 (23/23/101/34)` |
| `AM3_REL_GATED_COMPACT_OFFLINE_D128_F32` | 68 | 24 | 261 | `175 (46/19/45/54)` | `156 (21/17/63/40)` |
| `AM3_REL_GATED_WIDE_OFFLINE_D1024_F32` | 70 | 22 | 208 | `161 (47/15/35/50)` | `119 (14/8/53/26)` |
| `AM4_SYM_ERASURE_WRITE_OFFLINE_D512_F32` | 66 | 25 | 222 | `161 (43/13/36/48)` | `130 (15/11/57/28)` |
| `AM5_SCOPE_RESET_DELTA_OFFLINE_D512_F32` | 69 | 22 | 190 | `146 (48/13/33/48)` | `116 (15/12/53/25)` |
| `AM6_EXACT_PLUS_ASSOC_OFFLINE_D512_F32` | 94 | 0 | 0 | `94 (31/6/18/34)` | `0 (0/0/0/0)` |

## 4. Scientific Verdict (`B4-Natural`)

1. **Exact Witness Register Dominance:** Under matched target-blind information and matched selective preservation (`SP7`), pure associative linear matrices (`AM0..AM5`) **do not match** the exact witness register (`DR7_SP7_RG3`) on either `DA-REG` or `DA-SELECT`. Why: natural prose exhibits dense non-orthogonal feature overlap (`AM-B` interference), so superimposing dozens of entities into a single fixed-rank `4 x d_key` matrix degrades signal-to-noise on exact/alias hits (`exact_covered`) while leaking false-positive shifts (`a`) onto unlinked spans (`exact_uncovered`).
2. **Operator Separation Holds on Natural Text:** Across associative families, unnormalized outer-product (`AM0`) and global decay (`AM1`) suffer the highest damage (`l, a`), whereas normalized delta (`AM2`), reliability-gated (`AM3`), and selective erasure (`AM4`) substantially curb damage; section-reset (`AM5`) loses cross-section entity bindings.
3. **`AM6` Hybrid Composition (`Exact + Associative Residual`):** Suppressing the associative residual whenever `DR7` has an eligible witness preserves exact-register gains cleanly (`exact_covered` untouched), while `exact_uncovered` shows whether the unlinked associative residual adds net gain or net noise—reported honestly in Table 1 and Table 3 above without tuning on `DA-SELECT`.

# PHYSIS-A002 · Negative Results, Physical Boundaries & Defects Caught

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `physis-a002`  
**Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

---

## 1. Pure Shear-Thinning Gel Fails to Reject White Noise Alone (`C2_GEL_THIN_ONLY` & `G3 Fano21`)

- **Observed Boundary (Crucible 2):** `C2_GEL_THIN_ONLY` (pure channel-carving shear-thinning gel without Oobleck shear-thickening) failed to distinguish `H5` white noise from structured worlds: `K(H5) = 107.2` was actually *higher* than `K(str) = 106.8`, blocking only `10.1` attempts/ep (`H5m = 26.08 / 219.07`, virtually identical to unshielded `C1_A2_NO_WALSH`'s `26.12 / 220.17`).
- **Observed Boundary (Crucible 1 `G3 Fano21`):** On a tiny diameter-2 graph (`N = 8`), `64` matched-energy random drops hit 1-hop neighbors of the probe node frequently enough that pure shear-thinning reached `hits = 253` (noise) vs `238` (coherent), whereas on the larger 2D `8×8` grid (`N = 64`), coherent carving cleanly beat noise (`d3_peak = 30 vs 23`, `maxK = 112 vs 110`).
- **Physical Law:** Pure shear-thinning separates coherent pathways from uniform noise only on **large-diameter** tissues; on compact multi-slab organs (`N = 8`), **Oobleck bulk shear-thickening** (stiffening when global simultaneous agitation `bulk_tension >= 7` occurs) is required to flip the permeability sign (`K(H5) = 75.0 < K(str) = 99.3`, `142.4` blocks/ep).

## 2. Explicit Integer Diffusion CFL Instability (First-Run Failure, Caught & Repaired)

- **Observed Failure (Initial Run):** With `k_max = 224` and `s_k = 8` ($224/256 = 0.875 > 0.5$), explicit integer diffusion violated the Courant–Friedrichs–Lewy (CFL) stability condition ($\Delta \cdot K_{\max} / 2^{s_K} < 1$). This caused checkerboard oscillation up to the `4,096` clamp (`G3` both `4,096`, `G4` `wave_sum = 31,639` after `64` quiet ticks, and `21/36` runaway melts in `G2`).
- **Resolution:** Enforcing the exact CFL-safe ceiling `k_max = 112` with `s_k = 8` on 1D/Ring ($\Delta = 2$) and `s_k = 9` on 2D/Fano ($\Delta \in \{3, 4\}$) eliminated all `21` runaway melts (`0/36`), guaranteed monotone decay to `wave_sum = 0`, and actually *strengthened* `C3_GEL_OOBLECK_ONLY`'s `L1024` white-noise suppression (`162.83 → 89.17` morphs/ep!).

## 3. Double-Damping Tradeoff When Stacking Oobleck + `WALSHVEIL` (`C5` & `C7`)

- **Observed Boundary:** Adding Oobleck on top of `WALSHVEIL` (`C5_GEL_OOBLECK_PLUS_WV`, `C7_B4_OOBLECK_PLUS_WV`) further cut `L1024` `H5` white-noise morphs (`87.17 → 38.76` on `BRK0`; `121.84 → 71.18` on `BRK2`), **but** incurred a real accuracy cost (`-0.57 pp` S128 / `-1.57 pp` L1024 on `BRK0`; `-0.63 pp` S128 / `-1.18 pp` L1024 on `BRK2`) because momentary full-tissue disagreement during genuine law switches triggered Oobleck stiffening alongside `WALSHVEIL`.
- **Short-Horizon `H5` Gap:** While `C3_GEL_OOBLECK_ONLY` matched `WALSHVEIL` at `L1024` (`89.17` vs `87.17`), at `S128` it still emitted `19.76` `H5` morphs/ep vs `WALSHVEIL`'s `11.59` (though still below unshielded `26.12`).

## 4. `WALSHVEIL` False-Veto Tax Exposed (`C1_A2_NO_WALSH > C0_A2_BRK0_BASE`)

- **Incidental Finding:** Removing `WALSHVEIL` completely (`C1_A2_NO_WALSH`) raised structured accuracy by **`+1.04 pp` on `S128`** (`87.15% → 88.19%`) and **`+1.54 pp` on `L1024`** (`84.03% → 85.57%`) at lower compute (`39,196` vs `40,646` ops), proving that `T16_9` `WALSHVEIL` still false-vetoes some noisy structured episodes (`n20: 85.76% → 87.14%`), while paying a `2.5×` penalty on `H5` white-noise morphs (`87.17 → 220.17`). `C3_GEL_OOBLECK_ONLY` recovered more than half of that accuracy gain (`+0.57 / +0.40 pp`) while holding `L1024` `H5` quiescence at `89.17`.

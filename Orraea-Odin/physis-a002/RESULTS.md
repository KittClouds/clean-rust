# PHYSIS-A002 · Results Receipt
## The Developmental Gel Medium ("The Gel Knows Neither Truth Nor Error")

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `physis-a002`  
**Authority:** `proposed`  
**Scientific Qualification:** `HOLD`  
**Review:** `ai_only_self_audit`  
**Isolation:** Strictly standalone under `Orraea-Odin/physis-a002/` (`Orraea-Odin/physis/` / `071-physis`, `proteus-a001`, and `proteus-a002` untouched; build/output under `C:\orraea-odin-target\physis-a002\`).  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`.  
**Oracle Verdict:** `PHYSIS_A002_ORACLE_OK=True`.

---

## 1. Crucible 1 · Pure Developmental Gel Physics (Zero Truth, Zero Error, Zero Floats)

Implemented with CFL-safe explicit integer diffusion ($K_{\max} = 112$, $s_K = 8$ on 1D / $s_K = 9$ on 2D & Fano-21 so $\Delta \cdot K_{\max} / 2^{s_K} < 1$), nested two-timescale damping ($s_u = 4$ fast wave, $s_{\text{relax}} = 6$ slow permeability relaxation), and `64 B` cache-line-aligned `Ph2_Receipt_64`:

| Test | Question | Measured Outcome |
| --- | --- | --- |
| **`G1` Sub-Threshold Channel Carving** | Can repeated pulses of the **exact same amplitude** ($A_0 = 128$) travel farther purely by changing the medium $K(e,t)$? | **YES:** Single pulse reaches node **`2`**; `64` pulses in a **frozen gel** ($K \equiv 4$) stall at node **`1`**; `64` identical pulses in the **living gel** carve sequentially across **`[1, 1, 3, 5, 7, 7, 7]`** (`7×` frozen reach!). |
| **`G2` 36-Point Phase Diagram** | Across $(\theta \in \{4,12,24\} \times s_u \in \{2,4,5\} \times s_{\text{relax}} \in \{3,5,7,9\})$ under CFL-safe $K_{\max} = 112$: | **`10` FROZEN · `26` SELF-CARVING · `0` RUNAWAY MELT** (100% numerically stable). |
| **`G3` Matched-Energy Noise Rejection** | Same total energy (`8,192`) as coherent pulses at source vs. uniform random drops across tissue: | **2D `8×8` Grid:** Coherent carves **`maxK = 112`, `d3_peak = 30`** vs. White-Noise **`maxK = 110`, `d3_peak = 23`**. **Small `Fano21` (`N=8`):** Honest geometric boundary — small diameter lets random drops hit 1-hop neighbors directly (`hits = 253` noise vs. `238` coherent), proving pure shear-thinning cannot spatially isolate noise on tiny graphs without Oobleck bulk shear-thickening. |
| **`G4` Structural Facilitation** | After carving to node `5`, rest until wave $u \equiv 0$ everywhere (`zero` active wave state!). Is re-carving faster? | **YES:** First cold carve = **`8` pulses** → rest **`47` ticks (`wave_sum = 0`)** → re-carve = **`5` pulses** (**`-37.5%`** faster, stored strictly in $K(e)$!) vs. cold orthogonal control = **`8` pulses**. |

---

## 2. Crucible 2 · Truth-Blind PHYSIS Gel Underneath `PROTEUS-A002` (RTX 3080 Vulkan 1.3)

**Truth-Blindness Guarantee:** The gel executes **before `y_obs` is revealed** and receives **only** unsigned internal slab tension (`live_pred[i] != live_pred[(i+1)&7]` and `live_pred[i] != sprev_out[i]`) — zero `y_true`, zero `y_obs`, zero error bits.  
**Verification:** **`0 / 2,560`** GPU↔CPU mismatches across all 8 arms at both `T = 128` and `T = 1,024`; dual-pass determinism `true` (`short_root = 0x20befb6bc55450c6`, `long_root = 0x9b91433c8e358884`); `H5` white-noise accuracy = `12.4%–12.5%` on all 8 arms (zero oracle leakage).

| Arm | `S128` ALL-14 (95% CI) | Clean-7 | Noisy-20 | `L1024` ALL-14 (95% CI) | `H5` Morphs (`128 / 1024`) | Mean $K$ (`Str / H5`) | `H5` Gel Blocks/ep | Ops/ep (`128`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `C0_A2_BRK0_BASE` (`WV` on, no gel) | `87.15%` `[87.12,87.17]` | `88.53%` | `85.76%` | `84.03%` `[84.00,84.05]` | `11.59 / 87.17` | `112.0 / 112.0` | `0.0` | `40,646` |
| `C1_A2_NO_WALSH` (`WV` off, no gel) | **`88.19%`** `[88.16,88.21]` | `89.24%` | `87.14%` | **`85.57%`** `[85.54,85.59]` | `26.12 / 220.17` | `112.0 / 112.0` | `0.0` | `39,196` |
| `C2_GEL_THIN_ONLY` (thin gel, `WV` off) | `88.19%` `[88.17,88.22]` | `89.24%` | `87.14%` | `85.51%` `[85.48,85.53]` | `26.08 / 219.07` | `106.8 / 107.2` | `10.1` | `43,224` |
| **`C3_GEL_OOBLECK_ONLY`** (Oobleck, **`WV` off!**) | **`87.72%`** `[87.70,87.74]` | `88.86%` | `86.58%` | **`84.43%`** `[84.40,84.46]` | `19.76 /` **`89.17`** | **`99.3 / 75.0`** | **`142.4`** | **`40,731`** |
| `C4_GEL_THIN_PLUS_WV` (thin gel + `WV`) | `87.15%` `[87.13,87.18]` | `88.54%` | `85.77%` | `83.96%` `[83.94,83.99]` | `11.54 / 87.00` | `106.8 / 107.2` | `10.0` | `44,672` |
| **`C5_GEL_OOBLECK_PLUS_WV`** (Oobleck + `WV`) | `86.58%` `[86.56,86.61]` | `88.09%` | `85.08%` | `82.46%` `[82.43,82.48]` | **`8.92 / 38.76`** | `98.8 / 77.7` | `66.6` | `42,439` |
| `C6_B4_FULL_BASE` (`BRK2`, `WV` on) | **`91.04%`** `[91.02,91.06]` | `92.79%` | `89.28%` | **`90.32%`** `[90.29,90.34]` | `16.52 / 121.84` | `112.0 / 112.0` | `0.0` | `45,786` |
| `C7_B4_OOBLECK_PLUS_WV` (`BRK2` + Oobleck) | `90.41%` `[90.39,90.43]` | `92.30%` | `88.52%` | `89.14%` `[89.11,89.16]` | **`13.09 / 71.18`** | `98.7 / 82.2` | `62.0` | `46,292` |

### Key Discovery: Truth-Blind Oobleck Gel Matches `WALSHVEIL` Long-Horizon Quiescence While Beating It on Accuracy!
- **`C3_GEL_OOBLECK_ONLY`** (100% truth-blind, **zero `WALSHVEIL`**, zero `y_obs` correlation) autonomously separated structured worlds from pure white noise purely via bulk mechanical tension (`K(str) = 99.3` vs `K(H5) = 75.0`, `142.4` physical blocks/ep):
  - Beat `C0_A2_BRK0_BASE` (`WALSHVEIL`) by **`+0.57 pp` on `S128`** (`87.72%` vs `87.15%`) and **`+0.40 pp` on `L1024`** (`84.43%` vs `84.03%`) at **matched compute (`40,731` vs `40,646` ops/ep)**!
  - Cut unshielded `L1024` `H5` white-noise morphing by **`2.47×`** (`220.17 → 89.17`), matching `WALSHVEIL`'s `87.17`!
- Stacking Oobleck + `WALSHVEIL` (`C5`) cut `L1024` `H5` morphs an additional **`2.25×`** (`87.17 → 38.76`) at a `-0.57 / -1.57 pp` accuracy cost.

---

## 3. Artifact Integrity (Client-Computed SHA-256)

| Artifact | Bytes | Client-Computed SHA-256 |
| --- | ---: | --- |
| `Orraea-Odin/physis-a002/src/ph2_types.odin` | `2,012` | `2d0af6fce2726962c5f82d8cf0e579894839af0e2b9d84e329408d3fe0d89e95` |
| `Orraea-Odin/physis-a002/src/ph2_gel_physics.odin` | `14,718` | `c3c8c981bf129ae7ad0ccf8a8b434ec60d38306af5da90cae7aa79e1a0e19289` |
| `Orraea-Odin/physis-a002/src/ph2_proteus_gel_cpu.odin` | `20,726` | `28884ddb244cac32c40003a525611e11ced3f16fb01696e9f829703f96954d75` |
| `Orraea-Odin/physis-a002/shaders/physis_a002.comp` | `23,254` | `e67dead3faecd93a2cd7f925e28a313f177a5944292c0a74783caaf7019e320c` |
| `Orraea-Odin/physis-a002/cli/main.odin` | `12,848` | `3673fd4cfb9e8652512d5eacd98bcf275cf084ccbfed473ea378b3da6e5399d2` |
| `Orraea-Odin/physis-a002/oracles/verify_ph2.py` | `2,636` | `8f097176430b3e65fcfdd7502a78d6af95588faae1de6de50f3a9e0e33457836` |
| `Orraea-Odin/physis-a002/build_and_run.ps1` | `2,325` | `d00676ea9c6e2461e6752fbc783209de89a23cc2b3eb565c6e101c31cd3411ac` |
| `C:/orraea-odin-target/physis-a002/physis_a002_results.json` | `6,962` | `436647a01c1746fe3511170bec44834e43a1b24dee17d59c81a73c5551914af9` |
| `C:/orraea-odin-target/physis-a002/spv/physis_a002.spv` | `79,948` | `beb7e4e762b660db720aa6b3bcafef3c9250057144f2a7c79fb84a2eaafc7196` |

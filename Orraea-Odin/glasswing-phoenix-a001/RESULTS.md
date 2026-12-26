# `glasswing-phoenix-a001` — Complete Verification & Untouched 64-Seed Confirmation Results

- **Campaign:** `glasswing-phoenix-v01` · **Attempt:** `phoenix-a001`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Lineage:** Standalone sibling importing frozen [`glasswing-tempest-a002/src`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-tempest-a002/src) directly read-only (`12/12` predecessor SHA-256 verified untouched).
- **Seed Discipline:** Discovery hillclimb (Iter-0..Iter-9) used **only** seeds `501..532`. All headline results below come from **64 completely untouched confirmation seeds** split into two independent 32-seed cohorts: **Set A (`701..732`)** and **Set B (`901..932`)**.

---

## 1. ABI Footprints, Hygiene & Determinism

| Metric | Value | Gate |
| --- | --- | --- |
| `size_of(GW_TinyWingV5)` (frozen `a002`) | `47,788 B` | Reference |
| `size_of(PHX_WingV2)` (Phoenix V2) | `49,764 B` | `<= 57,344 B` (`56 KiB`) PASS |
| `size_of(PHX_WingV3)` (Phoenix V3) | `49,256 B` | `<= 57,344 B` (`56 KiB`) PASS |
| `size_of(PHX_Vault_V3)` (8 complete worlds + 64 crystals) | `3,920 B` | Inline inside `PHX_WingV3` |
| `size_of(PHX_Plane)` (24-var weighted integer LTF) | `26 B` | Exact (`24 i8 + 1 i16`) |
| `size_of(PHX_Sketch64)` (`D = 64` M1 + C2 streaming sketch) | `4,292 B` | `300×` smaller than `C(64,4) = 1.27 MiB` |
| `size_of(PHX_Retina64_V3)` (D=64 continual shifting-support retina) | `7,744 B` | L1-cache resident |
| Static hygiene (`src/*.odin`, 7 files) | `float_hits=0, do_hits=0, alloc_hits=0` | PASS |
| Odin unit tests ([`tests/phx_test.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/tests/phx_test.odin)) | `6/6` PASS (`0` memory leaks, `4,000` complement label-flip zero-leakage checks across V2+V3) | PASS |
| Predecessor custody (`glasswing-tempest-a002/src`) | `12/12` SHA-256 exact match, `git status` clean | PASS |
| Dual-run confirmation determinism (`run1 == run2`) | SHA-256 `abbeb4be1fe574bf31013b881496c88f5bc183ec51d2d196ab53dea2aa14efc2` (exact match) | PASS |
| Stationary false alarms (V3, `64 seeds × 16,384t`) | **`0 / 1,048,576` ticks** (`0 / 524,288` on `701..732` + `0 / 524,288` on `901..932`) | PASS |

---

## 2. Head-to-Head Continual Multi-Output Scoreboard (`a002` vs `Phoenix V2` vs `Phoenix V3`)

### Confirmation Set A (`seeds 701..732`, 32 untouched seeds)

| Regime | Frozen `a002` (`TinyWingV5`) | `Phoenix V2` (`PHX_WingV2`) | **`Phoenix V3` (`PHX_WingV3`)** | V3 vs `a002` |
| --- | ---: | ---: | ---: | ---: |
| **`abrupt_swap`** | `30/32` (`3.90t`) | `30/32` (`3.40t`) | **`32/32` (`4.75t`)** | **`+2/32` (100%)** |
| **`gradual_512_ramp`** | `26/32` · `83.06%` | `31/32` · `94.97%` | **`31/32` · `94.94%`** (`all 78.35%`) | **`+11.88 pp`** |
| **`joint`** (`l256` / `all`) | `95.05%` / `88.58%` | `91.93%` (`vh=110`) | **`97.47%` / `92.42%`** (`vh=0`) | **`+2.42 / +3.84 pp`** |
| **`unbalanced`** (`l256` / `all`) | `95.50%` / `87.57%` | `93.63%` (`vh=112`) | **`97.52%` / `92.07%`** (`vh=1`) | **`+2.02 / +4.50 pp`** |
| **`pairedEven`** (`l256` / `all`) | `82.17%` / `73.93%` | `85.53%` (`vh=0`) | **`95.03%` / `83.89%`** (`vh=0`) | **`+12.86 / +9.96 pp`** |
| **`newSkills`** (`l256` / `all`) | `90.90%` / `78.72%` | `87.81%` (`vh=104`) | **`92.60%` / `82.14%`** (`vh=0`) | **`+1.70 / +3.42 pp`** |
| **`pure3xor_gates`** (`l256` / `all`) | `95.25%` / `80.70%` | `98.37%` / `88.24%` | **`99.55%` / `90.14%`** (`vh=0`) | **`+4.30 / +9.44 pp`** |
| **`6-stage A→B→C→D→A→B`** (`early` / `tail`) | `58.86%` / `59.89%` (`0` hits) | `64.93%` / `71.90%` | **`86.81%` / `86.88%`** (`50/64` hits) | **`+27.95 / +26.99 pp`** |
| **`stationary_fa`** (`524,288t`) | — | — | **`0 / 524,288`** | **0 FA** |

### Confirmation Set B (`seeds 901..932`, 32 brand-new untouched seeds)

| Regime | Frozen `a002` (`TinyWingV5`) | `Phoenix V2` (`PHX_WingV2`) | **`Phoenix V3` (`PHX_WingV3`)** | V3 vs `a002` |
| --- | ---: | ---: | ---: | ---: |
| **`abrupt_swap`** | `25/32` (`3.60t`) | `25/32` (`3.52t`) | **`32/32` (`5.31t`)** | **`+7/32` (100%)** |
| **`gradual_512_ramp`** | `20/32` · `74.98%` | `32/32` · `93.19%` | **`30/32` · `94.33%`** (`all 79.29%`) | **`+19.35 pp`** |
| **`joint`** (`l256` / `all`) | `97.37%` / `90.00%` | `93.80%` | **`99.37%` / `93.61%`** (`vh=0`) | **`+2.00 / +3.61 pp`** |
| **`unbalanced`** (`l256` / `all`) | `97.71%` / `89.83%` | `93.16%` | **`98.07%` / `92.64%`** (`vh=0`) | **`+0.36 / +2.81 pp`** |
| **`pairedEven`** (`l256` / `all`) | `88.31%` / `79.31%` | `86.69%` | **`99.04%` / `89.24%`** (`vh=2`) | **`+10.73 / +9.93 pp`** |
| **`newSkills`** (`l256` / `all`) | `91.56%` / `79.32%` | `86.27%` | **`95.45%` / `84.54%`** (`vh=0`) | **`+3.89 / +5.22 pp`** |
| **`pure3xor_gates`** (`l256` / `all`) | `89.84%` / `78.15%` | `95.14%` | **`93.89%` / `85.04%`** (`vh=1`) | **`+4.05 / +6.89 pp`** |
| **`6-stage A→B→C→D→A→B`** (`early` / `tail`) | `58.46%` / `60.19%` (`0` hits) | `62.67%` / `69.11%` | **`83.69%` / `83.76%`** (`46/64` hits) | **`+25.23 / +23.57 pp`** |
| **`stationary_fa`** (`524,288t`) | — | — | **`0 / 524,288`** | **0 FA** |

**Pooled 64-seed V3 dominance:** Phoenix V3 outperforms frozen `glasswing-tempest-a002` on **every single multi-output continual regime in both independent 32-seed cohorts** (`64/64` abrupt swap, `+15.6 pp` mean gradual ramp, `+11.8 pp` `pairedEven`, `+25.3 pp` 6-stage continual return, `+8.2 pp` `all`-tick `pure3xor_gates`, `0 / 1,048,576` stationary false alarms).

---

## 3. Polymorphic 3-Type Crystal & Anytime Stopping (`8 B Maj` + `26 B Plane` + `202 B LUT6`)

| Target Family | `a002` (`701..732`) | **`V3` (`701..732`)** | `a002` (`901..932`) | **`V3` (`901..932`)** | V3 Crystal Choice (`701..732` / `901..932`) |
| --- | ---: | ---: | ---: | ---: | --- |
| `true_maj5_ctrl` | `100.00%` (`512t`) | **`100.00%`** (`256t`) | `100.00%` (`512t`) | **`100.00%`** (`260t`) | `32/32` Maj / `32/32` Maj (`0/64` false escalations, `2.0×` faster!) |
| `skew_21111` | `100.00%` | **`100.00%`** | `100.00%` | **`100.00%`** | `32/32` Plane / `32/32` Plane (`26 B` vs `202 B` LUT6!) |
| `skew_321mm` | `100.00%` | **`99.96%`** | `99.93%` | **`100.00%`** | `32/32` Plane / `28` Plane + `4` LUT6 |
| `skew_42111` | `99.75%` | **`99.11%`** | `99.95%` | **`99.84%`** | `16` Plane + `16` LUT6 / `16` Plane + `16` LUT6 (`0/64` false Maj) |
| `OOV_skew_43211` | `99.98%` | **`100.00%`** | `99.93%` | **`100.00%`** | `29` Plane + `3` LUT6 / `29` Plane + `3` LUT6 (`64/64` exact sup) |
| **`OOV_7var_skew211111`** | `87.81%` (`0/32` sup) | **`99.98%`** (`31/32` sup) | `88.36%` (`0/32` sup) | **`99.99%`** (`32/32` sup) | **`64/64` `26 B` Plane (`+11.90 pp` over `a002`!)** |
| **`OOV_11var_skew321..`** | `84.69%` (`0/32` sup) | **`97.88%`** (`26/32` sup) | `84.14%` (`0/32` sup) | **`97.92%`** (`24/32` sup) | **`64/64` `26 B` Plane (`+13.49 pp` over `a002`!)** |
| `AND_3` (non-maj) | — | **`100.00%`** | — | **`100.00%`** | `64/64` `26 B` Plane (auto-compressed!) |
| `MUX_3_sab` (non-maj) | — | **`100.00%`** | — | **`100.00%`** | `64/64` `202 B` LUT6 (auto-escalated!) |
| `DNF_ab_or_cd` (non-maj) | — | **`100.00%`** | — | **`100.00%`** | `64/64` `202 B` LUT6 (auto-escalated!) |
| `even_maj_4` (non-maj) | — | **`100.00%`** | — | **`100.00%`** | `64/64` `26 B` Plane (auto-compressed!) |

---

## 4. Breaking the `D = 24` Cage: `D = 64` Sparse Retina V3 + Shifting-Support Drift + Depth-2 `4-XOR`

| Crucible (`D = 64`, RAM = `7,744 B` / `1,204 B` vs `C(64,4) = 1.27 MiB`) | `701..732` (32 seeds) | `901..932` (32 seeds) | Pooled 64 Seeds |
| --- | ---: | ---: | ---: |
| `D64_Maj5` | `32/32` · **`100.00%`** | `32/32` · **`100.00%`** | **`64/64` · `100.00%`** |
| `D64_Skew7_2111111` | `32/32` · **`100.00%`** | `32/32` · **`100.00%`** | **`64/64` · `100.00%`** |
| `D64_MUX3` | `32/32` · **`100.00%`** | `32/32` · **`100.00%`** | **`64/64` · `100.00%`** |
| `D64_Blind_2XOR_Maj5` (`M1 = 0` everywhere!) | `32/32` · **`100.00%`** | `32/32` · **`100.00%`** | **`64/64` · `100.00%`** |
| **`D64_ShiftingSupport`** (disjoint 64-bit active support jump!) | `32/32` refocused · **`99.96%`** | `32/32` refocused · **`100.00%`** | **`64/64` · `99.98%`** |
| **`D64_Hier2_4XOR_16L1`** (`C2(C2)` in `1,204 B` over 16 L1 crystals!) | `32/32` · **`100.00%`** | `32/32` · **`100.00%`** | **`64/64` · `100.00%`** |

---

## 5. Five Structural Insights Extracted

1. **Complete-World Vault (`bank` + `model` in `432 B/world`) beats Feature-Only Vault by `+15–20 pp` and eliminates false recalls:** Verifying archived worlds directly by 32-tick bit error (`<= 12.5%`, `> 18σ` separated from new worlds' `~50%`) drops false recalls on brand-new worlds from `104–117` (V2) to `0–2` (V3) while lifting 6-stage `A→B→C→D→A→B` return from `60%` (`a002`) / `70%` (V2) to `84–87%` (V3, `96/128` resurrections).
2. **True Frozen-Baseline CUSUM eliminates the one-sided downward `mu_q8` ratchet:** `glasswing-tempest-a002`'s `gw_cusum_step` updates `mu_q8` only when `cusum == 0 && e_q8 <= mu_q8 + slack_q8`, ratcheting `mu_q8` downward over `7,000–10,000` ticks on imperfect stationary worlds. Freezing `exact_mu = (mu_acc << 8) / 32` strictly constant after 32-tick calibration yields **`0 / 1,048,576`** stationary false alarms while detecting **`64/64`** abrupt swaps and **`61/64`** gradual 512-tick ramps.
3. **26-byte surgical per-output `fb_need` self-healing prevents mid-`fb` shift corruption:** Re-queuing `1..6` stale outputs without wiping the bank or firing a full drift alarm lifts `pure3xor_gates` to `99.55%` (`701..732`) / `93.89%` (`901..932`) and beats `a002` by `+8.2 pp` across all-tick `pure3xor_gates`.
4. **Polymorphic 3-Type Crystals (`8 B Maj` + `26 B Plane` + `202 B LUT6`) break the 6-variable LUT wall:** `PHX_Plane` solves `7`-var and `11`-var skewed LTFs (`99.98–99.99%` and `97.88–97.92%` vs `a002`'s `88%` and `84%`) at **`7.8×` smaller footprint** than `GW_SupportLut6`, while automatically routing non-linearizable `MUX_3`/`DNF` to `LUT6` (`100.00%`) and compressing `AND_3`/`even_maj_4` into `26 B` Planes (`100.00%`).
5. **Sparsity (`PHX_Retina64_V3`, `4,292 B`) + Depth (`PHX_Hier2_Composer`, `1,204 B`) break the `D = 24` cage inside L1 cache:** Solving `D = 64` `Maj5`, `Skew7`, `MUX3`, blind `2-XOR`, continual shifting-support drift (`64/64`, `99.98%`), and Depth-2 `4-XOR` (`64/64`, `100.00%`) at `> 160×` less RAM than dense `C(64,4)`.

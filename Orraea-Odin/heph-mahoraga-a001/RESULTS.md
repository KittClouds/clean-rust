# `HEPH-MAHORAGA-A001` (Tile #104) · The Mahoraga Wheel Hephaestus Factorial

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `heph-mahoraga-a001`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Frozen Donor Custody:** `hephaestus/src` (`4` files, SHA-256 `6725f793228ea689eb9d26bc0772c3f7600a0dbe8b69c4453792b9383c75f409`) — 100% untouched.
- **Static Hygiene:** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` (`src/*.odin` + GLSL 460 shader).

---

## 1. Scale, Hardware, Parity & Determinism

| Metric | Verified Value |
| --- | --- |
| Factorial Design | `4` Core (`A0..A3`) × `4` Temporal (`B0..B3`) × `4` Shield (`C0..C3`) × `3` Memory (`D0..D2`) × `2` Noise (`E0..E1`) = **`384` architectures** × `6` Habitats (`H0..H5`) = **`2,304` cells** |
| Total Episodes / Ticks | **`9,437,184` 128-tick episodes** (**`1,207,959,552` ticks**) |
| Hardware & Validation | `NVIDIA GeForce RTX 3080` (`12,091 MiB` VRAM) · **`0` Vulkan validation errors** (`val=true`) |
| GPU ↔ CPU Bit-Exact Parity | **`0 / 4,096` mismatches** (all `2,304` cells sampled, exact 32-byte `Mh_Result_32` match) |
| Dual-Run Bit-Exact Determinism | **`run1 == run2`** · `final_receipt_root = 0xe32ef1ead84d3c5e` |
| Wall / GPU Time | **`349.9 ms`** Run 1 wall · **`369.9 ms`** GPU kernel total across both runs (`145` dispatches) |
| Unit Tests & Python Oracle | `1/1` Odin test (`2.36 ms`, `0` leaks) · **`MAHORAGA_ORACLE_OK=True`** (`29` Pareto-optimal architectures) |

---

## 2. The Range of Top Mahoraga Options (Pareto Frontier & Niche Archetypes)

Rather than a single universal king, the 1.21B-tick sweep maps **29 Pareto-optimal options** across `(Mean Accuracy, Compute Ops/ep, Pure-Noise Thrash)`:

| Archetype | Architecture (`A \| B \| C \| D`) | All-10 | Clean-5 | Noisy-20 | `H0` Fast | `H1` Ambush | `H2` Retro | `H3` Ctx | `H4` Comp (post) | Ops/ep | `H5` Thrash |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Clean-Stream Mahoraga Titan** | `A3_CW+NEM \| B1_JANUS \| C3_QMIND \| D2_MORPH` | `80.20%` | **`88.20%`** | `72.20%` | `78.0%` | `86.4%` | `86.1%` | `97.2%` | `93.3% (89.8%)` | `1,024.7` | `97.40` |
| **All-Weather Balanced (#1 All-10)** | `A1_CW15 \| B1_JANUS \| C3_QMIND \| D2_MORPH` | **`82.79%`** | `86.11%` | **`79.48%`** | `79.7%` | `86.9%` | `91.7%` | **`97.5%`** | `74.8% (51.8%)` | `674.8` | `37.96` |
| **Noise-Hardened Anti-Thrash** | `A3_CW+NEM \| B1_JANUS \| C2_LIQ_VISC \| D2_MORPH` | `74.28%` | `79.21%` | `69.35%` | `90.5%` | `90.6%` | `87.6%` | `30.5%` | **`96.8% (95.7%)`** | `687.5` | `26.01` |
| **Ambush & Retro Duelist** | `A3_CW+NEM \| B1_JANUS \| C1_JESTER2 \| D2_MORPH` | `73.58%` | `77.92%` | `69.24%` | `87.4%` | **`96.9%`** | **`95.7%`** | `14.7%` | `95.0% (93.1%)` | `1,106.3` | `97.37` |
| **Chrono-Splice Contextual** | `A3_CW+NEM \| B2_SPLICE \| C3_QMIND \| D2_MORPH` | `78.55%` | `87.40%` | `69.69%` | `76.6%` | `85.1%` | `85.6%` | `96.9%` | `92.8% (89.0%)` | `1,288.6` | `93.12` |
| **Zero-Thrash Minimalist** | `A0_STATIC \| B2_SPLICE \| C2_LIQ_VISC \| D2_MORPH` | `72.22%` | `76.33%` | `68.11%` | `91.2%` | `89.6%` | `92.0%` | `32.5%` | `76.3% (54.5%)` | `805.3` | **`9.23`** |
| **Lean Budget Specialist** | `A0_STATIC \| B0_FWD \| C3_QMIND \| D0_REG1` | `72.29%` | `74.71%` | `69.86%` | `84.4%` | `88.0%` | `37.9%` | `97.4%` | `65.9% (34.0%)` | **`470.0`** | `38.43` |
| **Baseline Control (Bare Kakashi)** | `A0_STATIC \| B0_FWD \| C0_NONE \| D0_REG1` | `59.24%` | `60.17%` | `58.32%` | `93.9%` | `91.9%` | `36.6%` | `12.5%` | `66.0% (33.8%)` | `383.9` | `38.24` |

---

## 3. Orthogonal Factor Marginals (Across All 192 Architectures)

- **Temporal / Counterfactual (`H2_COUNTERFACTUAL_RETRO`, clean):** `B0_FWD 29.90%` → **`B1_JANUS 91.66% (+61.76 pp)`** · **`B2_SPLICE 90.72% (+60.82 pp)`** · `B3_MT4X 67.62%`.
- **Contextual Obstruction (`H3_CONTEXTUAL_PARADOX`, clean):** `C0_NONE 18.30%` · `C1_JESTER2 18.32%` · `C2_LIQ_VISC 31.20%` → **`C3_QMIND 97.31% (+79.01 pp)`**.
- **Ambush Survival (`H1_AMBUSH_STORM`, clean):** `C0_NONE 85.67%` → **`C1_JESTER2 90.09% (+4.42 pp, peak 97.4%)`**.
- **Pure-Noise Anti-Thrash (`H5_PURE_NOISE_TRAP` switches/ep):** `C0_NONE 67.56` → **`C2_LIQ_VISC 17.90 (3.77× reduction, min 9.23)`**.
- **Compound Escalation (`H4_COMPOUND_ESCALATION` post-escalation, clean):** `D0_REG1 49.92%` · `D1_BANK4 49.95%` → **`D2_MORPH 66.19% (+16.27 pp, peak 95.7% with A3+D2)`**.

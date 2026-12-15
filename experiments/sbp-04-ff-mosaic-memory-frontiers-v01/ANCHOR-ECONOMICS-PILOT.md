# Anchor-Memory Economics Pilot (`Stage D`, `B = 2,048 B`, `T = 100`, `N = 120` Episodes)

| Mechanism | Alg Bytes (vs 2048 B) | Displaced Content | Protected Drift + 95% CI | Legit Key2 Err | Aux Content Ret |
|---|---:|---:|---:|---:|---:|
| D0_no_anchor_plus2slots | 1952 B (OK) | 0 slots | 0.1758 [0.1704, 0.1820] | 0.1364 | 1.00 |
| D1_ema_smoothing | 2048 B (OK) | 0 slots | 0.1398 [0.1356, 0.1446] | 0.9086 | 1.00 |
| D2_periodic_reset_compressed | 2048 B (OK) | 2 slots | 3.7195 [3.6101, 3.8311] | 1.2232 | 0.00 |
| D3_frozen_A4_3840B_overbudget | 3840 B (OVER) | 0 slots | 0.1034 [0.0989, 0.1079] | 0.1400 | 1.00 |
| D4_int8_quantized_anchors_2048B | 2048 B (OK) | 2 slots | 0.1037 [0.0992, 0.1082] | 0.1400 | 0.00 |
| D5_lowrank4_proj_anchors_1920B | 1920 B (OK) | 1 slots | 0.2167 [0.2105, 0.2232] | 0.1400 | 0.50 |

- **`D4_int8_quantized_anchors_2048B` (`2,048 B` all-in):** Matches full `D3_frozen_A4` (`3,840 B`, `0.1034`) protected drift reduction (**`0.1758 -> 0.1037`**, `-41.0%` vs `D0`) while fitting inside `2,048 B` by displacing `2` auxiliary content slots (`aux_content_ret: 1.00 -> 0.00`).
- **`D5_lowrank4_proj_anchors_1920B` (`1,920 B`):** Retains `50%` auxiliary content (`1` slot) yet rank-4 projection loses unvisited key accuracy (`prot_drift = 0.2167`, degrading protected alignment!).
- **Obsolete Anchor Counterexample (`CE #13`):** Unretracted old anchor reverts legitimate new `v0_new` (`err = 0.0 -> 1.5254`).

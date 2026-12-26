# SYNAPSE-Ω-v2 · Frontier Development Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `synapse-omega-v2` (isolated from `synapse-a001` baseline!)
- **Binary:** `C:/orraea-odin-target/synapse/v2/syn_v2.exe` (`450,560 B`, `e1ad7ba6a9d1a8e79073d8044689fc443dcdf056d4fd8750b4fee261a1d56fc6`)
- **Hygiene:** `SYN_V2_HYGIENE float_hits=0 do_hits=0` · **`verify_v2.py`: `5/5` PASS (`0` mismatches)**
- **Authority:** `proposed` · **Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`

| Track | Key Verified Result | Finding |
| --- | --- | --- |
| **`Ω01` · Activation-Weighted 2nd Plane (`+288 B` matched)** | `role_q_1p = 48 bp` · `random_p2 = 43 bp` · `weight_only_p2 = 21 bp` (**`0/5` outliers**) · **`act_weighted_p2 = 12 bp` (`5/5` outliers caught!)** | Independent calibration `E[x_j^2]·||E_{:j}||^2` cuts output NMSE **`4.0×` vs 1P** and **`1.75×` vs weight-only** at identical serialized bytes! |
| **`Ω02` · Adaptive Dispatch (4 workloads, Ryzen 7 5800X3D)** | `full_bp = 15,779 us` · `tmac_g4 = 120,399 us` · `adaptive = 14,971 us` · `oracle = 14,234 us` | Beats `full_bp` by **`-5.12%`** and `tmac_g4` by **`8.04×`** (within `+5.18%` of offline contract-valid oracle, dispatch overhead included!) |
| **`Ω03` · Lower-Plane Active Mask `m_x(b)` (`INT8 Top-8`)** | `active_static = 61,793` → **`rem_mask = 60,799` planes (`-994` saved, `0` flips, `0` soundness errs)** | Strictly tighter sound certificate than static `x_j != 0` |
| **`Ω04` · Certified Interval Recurrent LIF (`128×64` ticks)** | **`stateless_fire_broken`: `5` spike mm, `125/128` membrane divergences** · **`certified_interval_lif`: `0` spike mm, `0` enclosure viols, `215` exact collapses, `16,090 / 32,768` planes (`50.90%` avoided!)** | Proves stateless spike parity != trajectory parity; reset collapses interval width back to exact `0`! |
| **`Ω05` · Unconfounded Geometry (`[row_none, col_none, row_fwht, col_fwht, col_block16]`)** | `mixed = [3275, 47, 1249, 1248, 109]` · `same = [3281, 47, 1307, 1033, 104]` | De-confounds R2: FWHT helps `row` (`3275→1249`), hurts `col` (`47→1248`); unrotated `RoleQ` per-column dominates (`47 bp`) |
| **`Ω06` · Exact `NAF` Signed-Digit INT8 Recoding** | `0/256` roundtrip errs, `0/256` adj viols, `0` flips, `0` sound errs, **active bits `1,024 → 711` (`-30.57%`!)**, planes `66,922` vs `rem_mask 60,799` (`+10.1%`) | **Key negative/positive split discovery:** NAF wins `-30.57%` bit sparsity, loses `+10.1%` early-exit planes because signed unread digits yield symmetric bounds instead of two's-complement asymmetric `[−r·n−, +r·n+]` bounds! |

**Terminal Disposition:** `SYNAPSE_OMEGA_V2_COMPLETE__READY_FOR_REVIEW` · **`Qualification: HOLD`** · **`Authority: proposed`**.

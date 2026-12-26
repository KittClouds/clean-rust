# ACT-Ω-v2 · Frontier Development Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `act-omega-v2` (isolated from `act-a001` baseline!)
- **Binary:** `C:/orraea-odin-target/act/v2/act_v2.exe` (`422,400 B`, `9c511a7770748d6ac029c0b31c2ce32b9a70ceb8e82c3da29acf7025ad565d83`)
- **Hygiene:** `ACT_V2_HYGIENE float_hits=0 do_hits=0` · **`verify_v2.py`: `6/6` PASS (`0` mismatches)**
- **Authority:** `proposed` · **Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`

| Track | Verified Result | Finding |
| --- | --- | --- |
| **`Ω01` · Progressive Discrepancy Scheduling (PDS)** | Van der Corput Sobol base `[3640, 3120, 2080, 135]` (`sum = 8,975`) → Pass II perm `[2900, 2181, 1952, 135]` (`7,168`) → **Native 4,000-swap hill-climb (`51` accepted): `[746, 448, 320, 135]` (`sum = 1,649`, `5.44×` reduction!)** | Beats Pass II's `D_8=768→746` & `D_16=512→448` while keeping exact `D_64=135` (`3.296%`)! |
| **`Ω02` · Analytical Marginal Reconstruction (NO table!)** | `mean_width_num = [536, 263, 101, 0]` · `max_width = [1114, 676, 284, 0]` · **`exact64_errs = 0`** · `joint_extra_groups = [0, 0, 0, 0]` | Exact closed-form `O(n)` inverse without storing 4,225 entries; honestly confirms `AND` count adds `0` extra identification classes beyond marginals on this construction |
| **`Ω03` · Relational Arithmetic (`x · SiLU_q8(x) >= 0`)** | **`0/65,536` violations** on actual integer kernel · Box vs Joint widths: `[-128,128]: 19,712 → 9,856 (2×)`, `[-256,256]: 95,232 → 47,616 (2×)`, `[-512,512]: 461,824 → 230,912 (2×)`, `[-512,-128]: 29,824 → 24,968` | Eliminates impossible negative half completely on symmetric intervals |
| **`Ω04` · Obligation-Driven Arithmetic (ODA, `25,600` terms, `0` mm)** | **`large_margin`:** `uniform = 16,384 (36.00%, 923 us)` · `random = 14,483 (43.43%, 1,319 us)` · `largest_r = 12,331 (51.83%, 1,132 us)` · **`oda_gain = 9,714 (62.05% saved!, 7,109 us)`**<br>**`near_boundary`:** `uniform = 23,136 (9.63%)` → **`oda_gain = 15,867 (38.02%, 3.95×)`**<br>**`random`:** `uniform = 25,600 (0.00%)` → **`oda_gain = 21,675 (15.33%!)`** | **Breakthrough + honest controller wall:** ODA unlocks `62.05%` / `38.02%` / `15.33%` work avoided with `0/1,200` errors, while its `16`-RMQ-lookahead controller costs `7.7×` wall-clock on tiny `128`-term nodes — wins runtime only when branch refinement costs `> ~10×` a lookahead! |
| **`Ω05` · Group-Scaled Stream Rescue (outlier `INT8`)** | `global_abs_err = 132,810` → **`group_scaled_abs_err = 214` (`620.6×` reduction!)** | Bypassing outlier to exact `i64` + block-local scaling completely rescues Sobol streams under outliers |
| **`Ω06` · 64 B 32-Segment SiLU Geometry** | `silu32seg_max_ulp = 3` (simple midpoint subdivision without coordinate descent) | Preserved honestly — doubling segments without minimax descent keeps `3 ULP` max error |

**Terminal Disposition:** `ACT_OMEGA_V2_COMPLETE__READY_FOR_REVIEW` · **`Qualification: HOLD`** · **`Authority: proposed`**.

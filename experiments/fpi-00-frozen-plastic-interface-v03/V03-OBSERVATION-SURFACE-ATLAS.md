# V03-OBSERVATION-SURFACE-ATLAS · `fpi-00-frozen-plastic-interface-v03` (`Expedition 04`)

Selection and cross-architecture evaluation performed strictly on `DEV_R_TRAIN` (`240` prompts, `480` pairs) -> `DEV_R_TUNE` (`128` prompts, `288` pairs), inside Gate `00` `R01`–`R04` isolated subprocesses (`CUDA_VISIBLE_DEVICES="-1"`, `2` threads, `0x4000`, max incremental process-tree RSS `734.32 MiB <= 2,048 MiB`). Zero contact with `DEV_R_CONFIRM` occurred before locking selection in [V03-SENSOR-SELECTION-LEDGER.jsonl](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v03/V03-SENSOR-SELECTION-LEDGER.jsonl).

## 1. Candidate Surface Comparison on `DEV_R_TUNE` (`forced_choice_ba`)

| Surface | Width / Tier | `obs_val` (Lin) | `rel_role` (Lin) | `same_ctx` (`abs`/`sq`) | `same_ent` (`abs`/`sq`) | `same_key` (`abs`/`sq`) | `NC_06` max (`L/M`) | `corr_3cls` (`L / M`) | `bin_swap` (`L / M`) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `Sensor_L15Q` (**TUNE #1**) | `2048` (`std`) | `0.9896` | `0.7891` | `0.5903` / `0.6250` | `0.6354` / `0.6319` | `0.6667` / `0.6412` | `0.3278` | **`0.7986`** / `0.7361` | `0.8542` / `0.8333` |
| `Sensor_L14Q_L15Q` (`v02` ref) | `4096` (`std`) | `0.9896` | `0.7969` | `0.6111` / `0.6493` | `0.6493` / `0.6458` | `0.6644` / `0.6644` | `0.3833` | `0.7083` / `0.6667` | `0.9167` / `0.8750` |
| `Sensor_L14Q` | `2048` (`std`) | `0.7708` | `0.8594` | `0.6146` / `0.6007` | `0.6528` / `0.6910` | `0.6574` / `0.6528` | `0.3722` | `0.6667` / `0.6667` | **`0.9583`** / `0.9375` |
| `Sensor_L14O_L15Q` | `4096` (`std`) | `1.0000` | `0.8594` | `0.6319` / `0.6458` | `0.6458` / `0.6250` | `0.6644` / `0.6343` | `0.3278` | `0.7847` / `0.7153` | `0.8333` / `0.8542` |
| `Sensor_L14O_L14Q` | `4096` (`std`) | `1.0000` | `0.8750` | `0.6250` / `0.6076` | `0.6493` / `0.6528` | `0.6574` / `0.6389` | `0.3778` | `0.6806` / `0.6667` | `0.8958` / `0.8542` |
| `Sensor_L15O_L15Q` | `4096` (`std`) | `1.0000` | `0.8438` | `0.6215` / `0.6632` | `0.6389` / `0.6319` | `0.6528` / `0.6319` | `0.3278` | `0.7569` / `0.7500` | `0.7500` / `0.7500` |
| `Sensor_L14O` | `2048` (`std`) | `1.0000` | `0.8750` | `0.5208` / `0.5417` | `0.6146` / `0.6215` | `0.5463` / `0.5486` | `0.3333` | `0.5139` / `0.5069` | `0.7500` / `0.7500` |
| `Sensor_L15O` | `2048` (`std`) | `1.0000` | `0.8594` | `0.5451` / `0.5590` | `0.5764` / `0.5868` | `0.5347` / `0.5278` | `0.3333` | `0.5278` / `0.4722` | `0.7083` / `0.7083` |
| `Sensor_M_final` | `2048` (`std`) | `1.0000` | **`1.0000`** | `0.5660` / `0.5625` | `0.5972` / `0.6181` | `0.5301` / `0.5139` | `0.3222` | `0.5486` / `0.5278` | `0.6875` / `0.6042` |
| `Sensor_L14O_L15O_L15Q` (`6144` tier) | `6144` (`6144`) | `1.0000` | `0.8750` | `0.6215` / `0.6458` | `0.6424` / `0.6285` | `0.6551` / `0.6366` | `0.3278` | `0.7431` / `0.7153` | `0.7708` / `0.7500` |

**TUNE Eligibility Finding:** None of the 10 surfaces cleared **all** `DEV_R_TUNE` prerequisite gates simultaneously: intermediate `L14`/`L15` surfaces cleared `observed_value` (`0.9896–1.0000`, except `Sensor_L14Q = 0.7708`), `NC_06 <= 0.40`, and `same_key >= 0.60`, yet scored `0.7891–0.8750` (`< 0.90`) on `relation_role`; conversely `Sensor_M_final` cleared `relation_role = 1.0000` and `observed_value = 1.0000` yet failed `same_key` (`0.5301 < 0.60`) and `same_ctx` (`0.5660 < 0.60`).

## 2. Explicit `Obs`–`Query` Pairwise & Nonlinear Observers on `DEV_R_TUNE`

| Pair Spec | Feature Geometry | `corr_3cls` (Lin / MLP) | `bin_swap` (Lin / MLP) |
|---|---|---:|---:|
| `Pair_L14O_L14Q` | `abs_diff` | `0.6528` / `0.6667` | `0.7083` / `0.6875` |
| `Pair_L14O_L14Q` | `hadamard` | `0.5486` / `0.5556` | `0.7083` / `0.7292` |
| `Pair_L14O_L14Q` | `hybrid_4096` | `0.7083` / `0.6944` | `0.6250` / `0.6875` |
| `Pair_L15O_L15Q` | `abs_diff` | `0.6667` / `0.6736` | `0.8125` / `0.7500` |
| `Pair_L15O_L15Q` | `hadamard` | `0.4722` / `0.5278` | `0.6250` / `0.6458` |
| `Pair_L15O_L15Q` | `hybrid_4096` | `0.7500` / `0.6181` | `0.6667` / `0.7292` |
| `Pair_L14O_L15Q` | `abs_diff` | `0.7083` / `0.6736` | `0.7083` / `0.7500` |
| `Pair_L14O_L15Q` | `hadamard` | `0.5625` / `0.6181` | `0.7917` / `0.6875` |
| `Pair_L14O_L15Q` | `hybrid_4096` | `0.7083` / `0.6667` | `0.7917` / **`0.8750`** |
| `Pair_L15O_L14Q` | `abs_diff` | `0.6250` / `0.6181` | `0.7500` / `0.7500` |
| `Pair_L15O_L14Q` | `hadamard` | `0.5625` / `0.5764` | `0.6458` / `0.6875` |
| `Pair_L15O_L14Q` | `hybrid_4096` | `0.6319` / `0.6736` | `0.7083` / `0.6667` |

**Finding:** Neither explicit concatenation of `L14O`/`L15O` with `Query` spans, nor `|z_O - z_Q|`, Hadamard `z_O * z_Q`, `hybrid_4096`, `128`-ReLU MLP, nor `6144`-dim `Sensor_L14O_L15O_L15Q` outperformed `2048`-dim `Sensor_L15Q::surface_concat::lin` (`0.8264` composite on `DEV_R_TUNE`).

## 3. `NC-07` Duplicate-Width Controls (`DEV_R_TUNE` `observed_value_or_noobs`, `C/2` & `C/3`)

| Control | Reference | Width Multiplier | `max_abs_prob_diff` | Pass (`<= 1e-4`) |
|---|---|---:|---:|---|
| `Dup_L14O_x2` | `Sensor_L14O` | `2` (`C/2`) | `1.24e-13` | `true` |
| `Dup_L15O_x2` | `Sensor_L15O` | `2` (`C/2`) | `1.84e-13` | `true` |
| `Dup_L14Q_x2` | `Sensor_L14Q` | `2` (`C/2`) | `1.25e-13` | `true` |
| `Dup_L15Q_x2` | `Sensor_L15Q` | `2` (`C/2`) | `1.16e-13` | `true` |
| `Dup_M_final_x2` | `Sensor_M_final` | `2` (`C/2`) | `7.45e-13` | `true` |
| `Dup_L15Q_x3` | `Sensor_L15Q` | `3` (`C/3`) | `1.88e-13` | `true` |

## 4. `DEV_R_TUNE` Seen vs Unseen Syntax Diagnostic (`bin_role_swap`, Zero Confirm Contact)

| Surface | Seen Syntax (`S1_PROSE`, Unseen Vocab) | Unseen Syntax (`S4_KEYVAL`, Unseen Vocab) |
|---|---:|---:|
| `Sensor_L15Q` | `0.9583` | `0.6250` |
| `Sensor_L14O_L15Q` | `1.0000` | `0.6667` |
| `Sensor_L14Q` | `1.0000` | `0.9167` |

- **Separate Deterministic Symbolic Comparator (`DEV_R_TUNE`):** `correspondence_3cls = 1.0000`, `obs_value = 1.0000` (pure public-string regex baseline; strictly separated from all frozen neural tiers).

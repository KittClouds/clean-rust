# OBSERVATION-SURFACE-ATLAS · `LiquidAI/LFM3-1.7B-Base` (`fpi-00-frozen-plastic-interface-v02`)

**Evaluation Scope:** `DEV_TRAIN` (`3,072` `G4` rows, `seeds=[104000, 104003]`, train-only normalization + L2 tuning) → `DEV_TUNE` (`3,072` `G4` rows, `seeds=[204000, 204001]`), plus once-only `DEV_SENSOR_TEST` confirmation (`3,072` `G4` rows, `seeds=[304000, 304001]`, retired after single eval) and `768` `G0_LEGACY` historical rows.  
**Cluster Uncertainty Posture:** **`LIMITED_DEVELOPMENTAL_DISPOSITION`** (`n_seed_clusters = 2` per split; `16` paired `(seed, family)` bootstrap clusters; single template `[2]` in `DEV_TUNE`, `[3]` in `DEV_SENSOR_TEST`).

---

## 1. All 10 Candidate Surfaces + 6 Matched-Width Controls (`DEV_TUNE` Linear Probes)

| Surface | Dim | Tune Gate | Mean ID BA | `ObsVal (obs!=None)` | `Obs+NoObs (4c)` | `ObsPres` | `RelRole` | `SameCtx` | `SameEnt` | `SameKey` | `RoleSwap` |
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `Sensor_M_final` | 2048 | `False` | `0.7921` | `1.0000` | `0.9944` | `0.9477` | `1.0000` | `0.5583` | **`0.8183`** | `0.8194` | `0.3542` |
| `Sensor_F_final` | 2048 | `False` | `0.7336` | `0.7954` | `0.8708` | `1.0000` | `1.0000` | `0.6025` | `0.7092` | `0.7822` | `0.3750` |
| `Sensor_L14F` | 2048 | `False` | `0.6330` | `0.5898` | `0.6986` | `1.0000` | `0.9922` | `0.5625` | `0.5575` | `0.6556` | `0.3750` |
| `Sensor_L14Q` | 2048 | `False` | `0.8220` | `0.8185` | `0.8750` | `1.0000` | `1.0000` | **`0.6750`** | `0.6700` | `0.8406` | **`0.8750`** |
| `Sensor_L15F` | 2048 | `False` | `0.6680` | `0.6546` | `0.7132` | `1.0000` | `0.9479` | `0.6083` | `0.6267` | `0.7500` | `0.3750` |
| **`Sensor_L15Q`** | 2048 | **`True`** | `0.8299` | `0.9389` | `0.9479` | `1.0000` | `1.0000` | `0.6467` | `0.6808` | `0.8450` | `0.7500` |
| `Sensor_MF_final` | 4096 | `False` | `0.7954` | **`1.0000`** | **`1.0000`** | `1.0000` | `1.0000` | `0.5650` | **`0.8233`** | `0.8250` | `0.3542` |
| `Sensor_L14F_L15Q` | 4096 | `False` | `0.8034` | `0.9472` | `0.9542` | `1.0000` | `1.0000` | `0.6558` | `0.6917` | `0.8539` | `0.5208` |
| `Sensor_L15F_L15Q` | 4096 | `False` | `0.7994` | `0.9694` | `0.9542` | `1.0000` | `1.0000` | `0.6550` | `0.6625` | `0.8550` | `0.5000` |
| **`Sensor_L14Q_L15Q`** | 4096 | **`True`** | **`0.8552`** | `0.9472` | `0.9597` | `1.0000` | `1.0000` | `0.6650` | `0.7008` | **`0.8806`** | `0.8333` |

**Matched-Width `4096` Duplicate Controls (`NC_07` verified exact `0.0000` prob parity vs single-width):**
`Control_MM_final = 0.7921`, `Control_FF_final = 0.7336`, `Control_L14F_L14F = 0.6330`, `Control_L14Q_L14Q = 0.8220`, `Control_L15F_L15F = 0.6680`, `Control_L15Q_L15Q = 0.8299`.

---

## 2. Structural Geometry Finding

1. **Why Final-Position Surfaces (`F_final`, `L14F`, `L15F`) Underperform:** The public prompt ends with `"Candidates: c0, c1, c2."`; reading only the final token blurs both `observed_value` (`0.590–0.795`) and `RoleSwap_G4` (`0.375`, near random `1/3`).
2. **Why `M_final` / `MF_final` Excel at Value/Entity Yet Fail `RoleSwap`:** Full sequence mean pooling recovers `observed_value = 1.0000` and `same_entity = 0.818–0.823`, **but** bag-of-tokens averaging collapses `(ctx, ent)` order sensitivity (`RoleSwap = 0.3542`).
3. **Why Query-Span Surfaces (`L14Q`, `L15Q`, `L14Q_L15Q`) Win `DEV_TUNE`:** Pooling over `L14_conv` + `L15_global` query tokens yields the highest `same_address_key` (`0.8806`), `same_context` (`0.6650`), `RoleSwap` on Template 2 (`0.8333`), and `observed_value` (`0.9472`), beating BOTH `Sensor_L14Q`, `Sensor_L15Q`, and BOTH duplicate-width controls (`0.8220` / `0.8299`).
4. **Once-Only `DEV_SENSOR_TEST` Confirmation Outcome (`Sensor_L14Q_L15Q`):**
   - **Passed 7/8 identifiable gates on unseen `DEV_SENSOR_TEST` (`Template 3`):** `observed_presence = 1.0000`, `observed_value = 0.9306`, `observed_value_or_noobs = 0.9437`, `relation_role = 1.0000`, `same_context = 0.7675`, `same_entity = 0.6875`, `same_address_key = 0.7817`, `NC_06 = 0.3333` (`tie = 1.0`).
   - **Failed Cross-Template `RoleSwap` Confirmation:** `RoleSwap_G4` dropped from `0.8333` (prose Template 2) to **`0.5000`** (`[0.4167, 0.5833]` `< 0.60` gate) on unseen slash-delimited Template 3 (`Record {ctx}/{ent}:`), yielding a provisional diagnostic lock with unresolved cross-template syntactic role binding.

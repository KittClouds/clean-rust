# QUERY-LEAKAGE-REPORT · `fpi-00-frozen-plastic-interface-v02`

**Checks Covered:** `NC_06_ROTATION_QUERY_CHANCE_GATE` (all 10 candidate surfaces + 6 duplicate-width controls on `DEV_TUNE`, plus once-only confirmation on `DEV_SENSOR_TEST`) and `NC_07_WIDTH_CONTROL_REGULARIZATION_PARITY` (all 6 single-width vs duplicate-width controls).

---

## 1. Counterfactual Token-Sequence Identity (`NC_06`)

- **Audit Result:** Across all **`3,072 / 3,072`** counterfactual `(world_seed, family, step)` triples spanning `label_rotation in {0, 1, 2}` in `DEV_TRAIN`, `DEV_TUNE`, and `DEV_SENSOR_TEST`, the formatted query-only input strings (`Observation: None.\nQuery: {query}\nCandidates: {c0}, {c1}, {c2}.`) map to **the exact same deduplicated token-sequence ID (`len(cache_idx_set) == 1`)** while ground-truth `target_index` covers `{0, 1, 2}` with exact `1024 / 1024 / 1024` balance per split.
- **Implication:** Any deterministic function of frozen query-only LFM3 features is mathematically guaranteed to emit identical logits across all three rotations within each counterfactual triple, forcing balanced accuracy to exact `1/3` (`0.333333`).

---

## 2. Learned Query-Only Observer Results (`NC_06`)

| Partition | Surfaces Tested | Observer | Forced-Choice BA (`95% CI`) | Strict Tie-Aware Acc | Tie / Unknown Rate | Class Balance (`0/1/2`) | Gate (`<= 0.40`, `CI <= 0.45`) |
|---|---|---|---|---:|---:|---|---|
| `DEV_TUNE` | All 16 surfaces (`10` cand + `6` ctrl) | **Linear (Newton-CG)** | **`0.333333`** `[0.333333, 0.333333]` | **`0.000000`** | **`1.000000`** | `1024 / 1024 / 1024` | **PASS** |
| `DEV_TUNE` | All 16 surfaces (`10` cand + `6` ctrl) | **MLP (`128` ReLU)** | **`0.333333`** `[0.333333, 0.333333]` | `0.333333` | `0.000000` | `1024 / 1024 / 1024` | **PASS** |
| `DEV_SENSOR_TEST` | `Sensor_L14Q_L15Q` (once) | **Linear (Newton-CG)** | **`0.333333`** `[0.333333, 0.333333]` | **`0.000000`** | **`1.000000`** | `1024 / 1024 / 1024` | **PASS** |
| `DEV_SENSOR_TEST` | `Sensor_L14Q_L15Q` (once) | **MLP (`128` ReLU)** | **`0.333333`** `[0.333333, 0.333333]` | `0.333333` | `0.000000` | `1024 / 1024 / 1024` | **PASS** |

*Note:* As required by Section 9, the Linear observer's `0.0000` strict tie-aware accuracy reflects genuine `100%` uniform tied logits (`log_loss = 1.098612 = ln(3)`), AND both Forced-Choice BA (`0.333333`) and the unconstrained `MLP` (`0.333333`, `log_loss ~ 1.11–1.18`) independently verify **zero target leakage** across counterfactual token sequences.

---

## 3. Duplicate-Width Regularization Parity (`NC_07`, Tolerance `<= 1e-4`)

Verified across all 6 single-width surfaces (`observed_value_or_noobs`, `DEV_TUNE` probabilities, `float64` SVD-reduced Newton-CG optimizer converging to `< 1e-13` gradient norm):

| Control Pair (`2048` vs `4096`) | Max Prob Diff (`2x L2`: `[x, x]` @ `C/2`) | Max Prob Diff (`1/sqrt(2)` Scale @ `C`) | `<= 1e-4` Gate |
|---|---:|---:|---|
| `Sensor_M_final` vs `Control_MM_final` | `0.0` | `0.0` | **PASS** |
| `Sensor_F_final` vs `Control_FF_final` | `0.0` | `0.0` | **PASS** |
| `Sensor_L14F` vs `Control_L14F_L14F` | `0.0` | `0.0` | **PASS** |
| `Sensor_L14Q` vs `Control_L14Q_L14Q` | `0.0` | `0.0` | **PASS** |
| `Sensor_L15F` vs `Control_L15F_L15F` | `0.0` | `0.0` | **PASS** |
| `Sensor_L15Q` vs `Control_L15Q_L15Q` | `0.0` | `0.0` | **PASS** |

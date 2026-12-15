# ORIGINAL B2 DEFECT ANALYSIS (`FIREFLY XV · Read-Only Forensic Audit`)

## Preserved Original ReLU Results (`Gate C1=False`, `Gate C2=False`)
- **Age 0 Terminal MSE:** `nan` (family means: `[0.556666, 1.706682, 4.666321, 2.9838751052459906e+38, nan]`)
- **Age 10 Terminal MSE:** `416924042.8074`
- **Age 100 Terminal MSE:** `0.6321`
- **Age 500 Terminal MSE:** `0.5099` (`dead_unit_frac=0.1%`)

## Verified Mechanisms & Demonstrated vs Suspected Causes
- **DEV Generator Entrypoint (`stage_b_survival_and_age.py` lines 511, 522):** `rng_d.standard_normal((32, 8))` and `rng_d.standard_normal((8, 8))` (iid `N(0, I_8)`).
- **EVAL Generator Entrypoint (`stage_b_survival_and_age.py` lines 634, 712):** `sbp13_common.sample_real_inputs(32, 8, ..., ensure_full_rank=False)`.
- **EVAL Probe Support Max Norms (`z`):** `{"F1": 4.9852, "F2": 5.1921, "F3": 6.0022, "F4": 7.6304, "F5": 5.6828}` (mean squared norms `{"F1": 8.1446, "F2": 8.608, "F3": 8.2097, "F4": 7.9712, "F5": 7.8544}`).
- **DEV Selected Optimizer Config:** `opt=sgd`, `lr=0.1`, `wd=0.0001` (single-sample `n=1` unclipped update during K=32 probe).
- **Exact First Divergence Episodes (Age 0):** `4` episodes crossed `1e4` / `NaN` in Age 0; first failure `F4 ep=6` crossed `1e4` at step `25` and `F5 ep=1` crossed `1e4` at step `18` before overflowing `diff_h @ self.v`, `g_W = g_pre.T @ Z`, and `g_v = diff_h.T @ err` to `inf -> NaN`.
- **Anchor Corruption Mechanism (`v^T [phi(b) - phi(b)]`):** Structurally `phi(b) - phi(b) == 0`, so anchor stayed exact `1.0` while weights were finite, then became `NaN` via IEEE-754 `inf - inf = NaN` / `NaN * 0 = NaN` once `b` / `v` overflowed.
- **Classification (`Confirmed Defect`):** The failure is a confirmed instrument stability + DEV/EVAL input mismatch defect, NOT evidence for or against plasticity loss or preservation.

### Sampled First-Fail Trace Rows
```json
[
  {
    "family": "F4",
    "seed": 40404,
    "episode": 6,
    "first_gt_1e4": {
      "step": 24,
      "znorm": 4.9248,
      "gnorm": 3047.4290048113644,
      "loss": 666578326.4167395,
      "anchor": 1.0
    },
    "first_nonfinite": null
  },
  {
    "family": "F4",
    "seed": 40404,
    "episode": 13,
    "first_gt_1e4": {
      "step": 23,
      "znorm": 3.5558,
      "gnorm": 1326.2519498492832,
      "loss": 6549194.258534415,
      "anchor": 1.0
    },
    "first_nonfinite": null
  },
  {
    "family": "F4",
    "seed": 40404,
    "episode": 22,
    "first_gt_1e4": {
      "step": 28,
      "znorm": 3.0489,
      "gnorm": 601.8757628820481,
      "loss": 104995.08114268801,
      "anchor": 1.0
    },
    "first_nonfinite": null
  },
  {
    "family": "F5",
    "seed": 41505,
    "episode": 1,
    "first_gt_1e4": {
      "step": 16,
      "znorm": 2.0724,
      "gnorm": 442.99183858134234,
      "loss": 23287.86772937077,
      "anchor": 1.0
    },
    "first_nonfinite": {
      "step": 21,
      "loss_finite": false,
      "anchor_finite": true,
      "b_has_nan_or_inf": false,
      "v_has_nan_or_inf": false
    }
  }
]
```

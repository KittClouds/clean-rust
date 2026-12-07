# Mathematical Equivalence & Kernel Parity Report (`Stage M2 · GA-G10`)

**Receipts:**  
- [MATHEMATICAL-VERIFICATION-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/MATHEMATICAL-VERIFICATION-RECEIPT.json)  
- [RESOURCE-FRONTIER.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/RESOURCE-FRONTIER.json) (`kernel_k0_k4_micro`)  
**Implementation:** [src/kernel_m2.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/src/kernel_m2.rs)

## 1. Analytic Gradient, Masking & Numerical Stability (`GA-G10`)

- **Centered finite-difference verification:** `fd_max_rel_err = 3.264551672137864e-11` (`< 1e-7` gate passed cleanly).
- **Unavailable-label masking (`type_label: None`):** `masked_label_zero_grad_verified = true`; setting `type_label = None` produces strictly `0.0` gradient updates across all 4 conditional type weights and biases.
- **Extreme logits & tie abstention:** `numerical_extremes_and_tie_abstention_ok = true`; `stable_sigmoid` and `stable_log_softmax_4` show zero `NaN`/`Inf` under `+/- 1e6` inputs, and `safe_type_argmax` returns `None` (`ENTITY_TYPE_UNKNOWN`) on ties within `1e-9` rather than index-order bias (`all_math_verified = true`).

## 2. Physical Kernel Equivalence (`K0..K4` on `1,799` Shortrun `BF5` Candidates)

All 5 kernel variants share the `[w_e^T; W_t] x + b` `5`-channel representation (`242,788` bytes retained model state for `M4`):

| Kernel Variant | Median (ms) | p95 (ms) | Allocs / Scan | Bytes Alloc / Scan | Max `|Δ logit|` vs `K0` | Decision Mismatches |
|---|---:|---:|---:|---:|---:|---:|
| `K0_SCALAR_REF` (`f64`) | `5.7632` | `6.5136` | `2,546` | `5,058,048` | `0.0` | `0 / 1,799` |
| `K1_MATERIALIZED` | `5.9627` | `6.9061` | `2,546` | `5,058,048` | `0.0` | `0 / 1,799` |
| `K2_SHARED_SCRATCH` (`f32`) | `5.4689` | `6.3008` | `1` | `3,072` | `7.024e-7` | `0 / 1,799` |
| `K3_STREAMED_MULTI_HEAD` (`f32`) | `5.6554` | `6.5638` | `0` | `0` | `7.024e-7` | `0 / 1,799` |
| `K4_COMPILED_FLAT` (`f32`) | `6.4730` | `6.8558` | `0` | `0` | `7.024e-7` | `0 / 1,799` |

`K3` and `K4` eliminate **100%** of heap allocations inside feature traversal (`0` allocs, `0 B` vs `2,546` allocs / `5.06 MB` in `K0`/`K1`) with `max |Δ logit| = 7.02e-7 <= 1e-4` and **zero** admission or type decision mismatches.

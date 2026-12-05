# CAUSAL-COMPUTATIONAL-SEAM-ATLAS · `CLAUDIA-GF-A01`

**Generated UTC:** 2026-12-02T01:15:43.634371+00:00  
**Protocol (`NC-A01` Compliant):** Stateless isolated clones per arm on `B4_REVISION` `DEV_IN` counterfactual pairs (`n_pairs=96`).

---

## 1. Controlled Counterfactual Seam Interventions (6+ Arms)

### Locus: `E1_tp_seam`

| Arm | Target Match Counterfactual `y1` | Target Match Orig `y0` | Target Flipped | Protected Q Acc | Protected Q Unchanged | Protected Cand Acc | Mean Max Prot Drift |
|---|---:|---:|---:|---:|---:|---:|---:|
| `gf_oracle_reference` | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 7.49044 |
| `native_seam_swap` | 0.5435 | 0.4565 | 0.5435 | 1.0000 | 1.0000 | 1.0000 | 0.54854 |
| `norm_matched_random` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 0.51210 |
| `off_target_swap` | 0.3188 | 0.6159 | 0.3841 | 1.0000 | 1.0000 | 1.0000 | 1.11534 |
| `original` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |
| `sham_identity` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |

### Locus: `E1_hR_seam`

| Arm | Target Match Counterfactual `y1` | Target Match Orig `y0` | Target Flipped | Protected Q Acc | Protected Q Unchanged | Protected Cand Acc | Mean Max Prot Drift |
|---|---:|---:|---:|---:|---:|---:|---:|
| `gf_oracle_reference` | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 7.49044 |
| `native_seam_swap` | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.86879 |
| `norm_matched_random` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.16709 |
| `off_target_swap` | 0.2464 | 0.2899 | 0.7101 | 0.9538 | 0.9538 | 1.0000 | 6.53873 |
| `original` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |
| `sham_identity` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |

### Locus: `E4_stream_sep`

| Arm | Target Match Counterfactual `y1` | Target Match Orig `y0` | Target Flipped | Protected Q Acc | Protected Q Unchanged | Protected Cand Acc | Mean Max Prot Drift |
|---|---:|---:|---:|---:|---:|---:|---:|
| `gf_oracle_reference` | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 7.07969 |
| `native_both_stream_swap` | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |
| `native_rgcn_stream_swap` | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |
| `native_tp_stream_swap` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |
| `norm_matched_random` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |
| `off_target_swap` | 0.0725 | 0.5362 | 0.4638 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |
| `original` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |
| `sham_identity` | 0.0000 | 1.0000 | 0.0000 | 1.0000 | 1.0000 | 1.0000 | 0.00000 |

---

## 2. Collective Functional Geometry (§9.4 Protected Nullspace Projection on `E1` Pair `(h, E)` Seam)

- **Roots Tested:** `48`
- **Retained Orthogonal Fraction `||r_j|| / ||g_j||`:** Mean = `0.9406`, Median = `0.9342`, Min = `0.9160`
- **Protected Jacobian Singular Values Mean:** `s_1 = 1.1756`, `s_min = 0.000000`

| Steering Arm (`alpha * u`) | Target Flip to `y1` | Protected Query Acc | Mean Max Prot Logit Drift |
|---|---:|---:|---:|
| `nullspace_rj_a10` | 1.0000 | 1.0000 | 0.77798 |
| `nullspace_rj_a2` | 0.0000 | 1.0000 | 0.10742 |
| `nullspace_rj_a5` | 0.4583 | 1.0000 | 0.29959 |
| `unconstrained_gj_a10` | 1.0000 | 1.0000 | 1.65672 |
| `unconstrained_gj_a2` | 0.0000 | 1.0000 | 0.24068 |
| `unconstrained_gj_a5` | 0.4583 | 1.0000 | 0.65865 |

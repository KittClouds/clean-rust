# CONSTELLATION · COMPLETE NATIVE COMPUTATIONAL ECONOMICS

Measured on release binary `constellation-harness.exe` (`5,040` `H0-SCALE` 768D Gemma spans + `8D` FP16 Lorentz sidecar + `1,520`-vector real `.b4.phxq1` TQ4 artifact):

## Storage Accounting
- **Semantic FP32 (`5,040 x 768`):** `15,482,880` bytes (`14.77 MiB`)
- **Historical Duplicated Poincaré (`5,040 x 768`):** `15,482,880` bytes (`0 B` in factorized/independent Constellation)
- **FP16 Lorentz `H^8` Sidecar (`5,040 x 9`):** `90,720` bytes (**`0.5859%`** of semantic FP32)
- **TQ4 Merged Eval Artifact (`1,520` vectors):** `602,432` bytes

## Cold vs Warm Native Latencies (`us`)
- `sidecar_build_5040_h8`: **`258.5 us`**
- `tq4_open_verify_1520_cold_us`: **`1026.7 us`**

| Native Benchmark | Cold | Warm p50 | Warm p95 | Warm Mean |
|---|---:|---:|---:|---:|
| `historical_full_768d_poincare_scan_5040` | 5903.9 us | 5264.3 us | 5792.3 us | 5327.6 us |
| `factorized_hybrid_cos_plus_scalar_5040` | 2062.0 us | 1896.4 us | 2168.2 us | 1935.5 us |
| `lorentz_query_prep_h8` | 1.0 us | 0.2 us | 0.4 us | 0.2 us |
| `lorentz_linear_scan_5040_h8` | 88.4 us | 85.1 us | 160.5 us | 139.4 us |
| `lorentz_acosh_distance_scan_5040_h8` | 218.6 us | 206.6 us | 266.0 us | 222.7 us |
| `exact_tree_lca_scan_5040` | 5.1 us | 3.7 us | 7.9 us | 4.6 us |
| `semantic_exact_fp32_scan_5040` | 1516.4 us | 1560.0 us | 2383.2 us | 1728.9 us |
| `eval_all_factors_e2e_5040` | 1990.3 us | 2022.7 us | 3096.4 us | 2194.9 us |
| `certified_prune_two_phase_e2e_5040` | 1984.7 us | 1793.2 us | 2970.7 us | 2044.8 us |
| `tq4_search_1520` | 711.6 us | 145.4 us | 237.8 us | 163.8 us |
| `product_query_fuse_768d` | 3.9 us | 1.3 us | 1.8 us | 1.3 us |
| `simplex_feasibility_oracle_64x4` | 200.1 us | 55.1 us | 74.3 us | 59.6 us |
| `bounded_coupling_check_and_eval` | 11.1 us | 10.3 us | 17.0 us | 11.6 us |

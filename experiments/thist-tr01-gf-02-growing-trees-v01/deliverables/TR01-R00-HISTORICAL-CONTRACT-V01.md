# TR01-R00-HISTORICAL-CONTRACT-V01

**The computation PHOENIX-HYBRID-01 actually ran**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

Read from `experiments/phoenix-hybrid-01/src/geometry.rs` and the pinned kernels. This is not the display geometry or a treemap.

| item | value |
|---|---|
| corpora | H0: 507 spans, 20 dev queries. H0-SCALE: 5040 spans, 28 dev queries. Different compositions, so H0 → H0-SCALE is not a scaling experiment. |
| semantic vectors | EmbeddingGemma 300M Q4, 768-d, unit norm |
| structural input | `h = (max(heading_level,1) − 1) + min(start_byte/16384, 0.95)` |
| document coordinate | `p = r(h)·u`, curvature −1, `depth_scale = 0.45`, `Log1p`, floor 0.15 only when h>0, cap 12 |
| query coordinate (hybrid) | `HybridSpaceConfig::default()`: **`depth_scale = 1.0`**, depth 0.5, so h = ln 1.5 and r = 0.2 |
| hybrid distance | `0.72·(1 − s) + 0.28·d_P(p_q, p_d)`, score `1/(1+d)` |
| Poincaré-only | `exp(−d_P)`, query depth 1.0, curvature sweep 0.25 / 1 / 2 |
| cosine+depth control | `0.72·cos + 0.28·exp(−|ln 1.5 − ln(1+h)|)` |
| ranking | score descending, then numeric id; top 24 |
| precision | f32 kernels, f64 score accumulation |
| metrics | recall@5/10/20, MRR@10, nDCG@10, 1500-token packed variants |

`r(h) = tanh(k h / 2)/k`, `k = √c`, and `cosh(k d) = cosh(k(h1−h2)) + sinh(k h1)·sinh(k h2)·(1 − s)`.

## Discrepancies found

1. **Query and documents use different radial maps** (`depth_scale` 1.0 against 0.45). Not recorded in any inherited document.
2. **Weights:** the run used 0.72 / 0.28; the source default is 0.35 / 0.65. Both were evaluated and are reported separately.
3. The control's depth term uses `ln(1+h)` with no scale or floor, so "hybrid against cosine+depth" compares two different depth functions, not only two geometries.
4. The semantic term `1 − s` is not a metric (triangle inequality fails for angles 0°, 60°, 120°).

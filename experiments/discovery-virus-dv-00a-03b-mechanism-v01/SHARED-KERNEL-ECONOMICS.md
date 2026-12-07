# Shared Kernel Economics Report (`K0..K4 · Stage M10`)

**Receipts:** [RESOURCE-FRONTIER.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/RESOURCE-FRONTIER.json) · [RAW-BENCHMARK-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/RAW-BENCHMARK-RECEIPTS.json)  
**Host Isolation Status:** `PROVISIONAL_PARTIAL_ISOLATION` (`3` host CPU telemetry windows: `min 43.95%`, `median 47.61%`, `mean 48.36%`, `max 53.51%`)

## 1. Shared 5-Channel Sparse Layout

Both binary admission (`channel [0]`, weight `w_e`) and 4-way conditional typing (`channels [1..5]`, matrix `W_t`) share a single `5`-channel vector accumulator (`[f32; 5]` / `[f64; 5]`), matching the accumulator width of the frozen 5-class multiclass parent (`LinearScorer`). Thus `M2`/`M3`/`M4` perform **one feature traversal** (`s(x) = [w_e^T; W_t] x + b`) rather than two separate document passes.

## 2. Micro-Benchmark on `1,799` Shortrun `BF5` Candidates (`M4`, `242,788 B` Retained)

| Kernel Variant | Median (ms) | p95 (ms) | Heap Allocs / Scan | Heap Bytes Alloc / Scan | Max `|Δ logit|` vs `K0` | Decision Mismatches |
|---|---:|---:|---:|---:|---:|---:|
| `K0_SCALAR_REF` (`f64`) | `5.7632` | `6.5136` | `2,546` | `5,058,048` | `0.0` | `0` |
| `K1_MATERIALIZED` | `5.9627` | `6.9061` | `2,546` | `5,058,048` | `0.0` | `0` |
| `K2_SHARED_SCRATCH` (`f32`) | `5.4689` | `6.3008` | `1` | `3,072` | `7.024e-7` | `0` |
| `K3_STREAMED_MULTI_HEAD` (`f32`) | `5.6554` | `6.5638` | **`0`** | **`0`** | `7.024e-7` | `0` |
| `K4_COMPILED_FLAT` (`f32`) | `6.4730` | `6.8558` | **`0`** | **`0`** | `7.024e-7` | `0` |

**Finding:** Streaming (`K3`, `5.66 ms`) and flat compiled lookup (`K4`, `6.47 ms`) cut scoring heap churn from **`2,546` allocations (`5.06 MB`)** per scan to **`0` allocations (`0 B`)** with bit-identical admission/type decisions (`0` mismatches).

# CAUSAL-ANATOMY-AND-ECONOMICS-FRONTIER · AE-01

## 1. A6 Causal Perturbation Controls (`AE-DEV` subset, n=160; `AE-STRESS` distractor n=6, n=64)

| Specimen | Base | Zero State | Random State | Ep Swap | Bindings Shuffled | `n=6` Distractors | `T=1` -> `T=12` |
|---|---:|---:|---:|---:|---:|---:|---|
| `S1_GRU/STANDARD` | `0.4452` | `0.4194` | `0.4000` | `0.4516` | `0.0194` | `0.2969` | `0.471 -> 0.368` |
| `S2_CMM/STANDARD` | `0.4710` | `0.3806` | `0.4645` | `0.4581` | `0.0194` | `0.3125` | `0.471 -> 0.471` |
| `S3_FPI/S3-GUARDED` | `0.4968` | `0.4645` | `0.4645` | `0.5032` | `0.0387` | `0.2969` | `0.497 -> 0.484` |
| `S3_SEAM/STANDARD` | `0.4968` | `0.4581` | `0.4581` | `0.5097` | `0.0387` | `0.3125` | `0.497 -> 0.484` |
| `S4_PLASTIC_CTM/S4-GUARDED` | `0.4645` | `0.3806` | `0.3871` | `0.4645` | `0.0194` | `0.2344` | `0.458 -> 0.465` |

## 2. 3-Process x (5+30) CPU-Only Latency Benchmark

- **Host Isolation Status:** `PROVISIONAL_PARTIAL_ISOLATION` (`median_host_cpu_busy_pct = 55.0%`, threshold `<= 15.0%`).
- **ExactS0 Rust (`AE-CONFIRM`, 1,200 eps):** `p50 = 119.4 us`, `p95 = 24621.7 us`.

| Specimen (`W64`) | Acquire `p50` (ms) | Acquire `p95` (ms) | Query `p50` (ms) | Query `p95` (ms) | Peak RSS (MiB) |
|---|---:|---:|---:|---:|---:|
| `S1_MLP/STANDARD` | `46.988` | `52.869` | `11.753` | `14.067` | `532.62` |
| `S1_GRU/STANDARD` | `48.220` | `53.189` | `11.775` | `13.653` | `532.68` |
| `S2_CMM/STANDARD` | `52.746` | `62.614` | `15.632` | `18.885` | `535.35` |
| `S3_FPI/S3-GUARDED` | `55.026` | `62.045` | `12.812` | `15.255` | `533.16` |
| `S3_SEAM/STANDARD` | `53.785` | `59.297` | `12.060` | `14.435` | `533.56` |
| `S4_PLASTIC_CTM/S4-GUARDED` | `49.110` | `55.083` | `14.004` | `17.004` | `534.94` |

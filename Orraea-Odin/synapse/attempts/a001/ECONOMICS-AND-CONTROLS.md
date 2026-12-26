# SYNAPSE-a001 · Native Performance & Economics Ledger (Ryzen 7 5800X3D)

All timings are **end-to-end wall-clock microseconds/nanoseconds** (including input bitplane encoding, active-mask construction, T-MAC LUT construction, and Top-8 insertion) on **AMD Ryzen 7 5800X3D (96 MiB L3 V-Cache)**, Odin `dev-2026-12-nightly:709b1cf`, bounds checks ON, single-threaded, `50%`-sparse INT4 activations (resident) / `75%`-sparse (nonresident).

| Regime | Shape (`R×K`) | `full_bp_exact` | `tmac_g2_exact` | `tmac_g4_exact` | **`row_active_top8`** | Winner |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| `resident_l2` | `256×64` | `8.97 us` | `21.59 us` | `9.82 us` | **`8.32 us`** | **`row_active_top8` (`1.08×`)** |
| `resident_l2` | `256×256` | `17.06 us` | `73.01 us` | `58.92 us` | **`13.83 us`** | **`row_active_top8` (`1.23×`)** |
| `resident_l2` | `256×1024` | `24.62 us` | `367.32 us` | `176.63 us` | **`18.24 us`** | **`row_active_top8` (`1.35×`)** |
| `resident_l2` | `256×4096` | `76.65 us` | `1,424.53 us` | `832.88 us` | **`68.65 us`** | **`row_active_top8` (`1.12×`)** |
| **`nonresident_128MiB` (> 96 MiB L3)** | `32768×16384` | **`20,260.5 us`** | — | — | `20,846.0 us` | **`full_bp_exact` (`1.03×`, DRAM-bound!)** |

## Representation Serialized Byte Crossover (`64×256 = 16,384` weights, incl. header & metadata)

| Zero Density `z` | `DUAL_BITPLANE` | `PACKED_TRIT` | `BITCOS_SPARSE` | Selected (Actual Bytes) |
| ---: | ---: | ---: | ---: | --- |
| `0%` | `4,116 B` | **`3,297 B`** | `4,120 B` | `PACKED_TRIT` |
| `20%` | `4,116 B` | **`3,297 B`** | `3,711 B` | `PACKED_TRIT` |
| `40%` | `4,116 B` | `3,297 B` | **`3,290 B`** | `BITCOS_SPARSE` |
| `50%` | `4,116 B` | `3,297 B` | **`3,080 B`** | `BITCOS_SPARSE` |
| `75%` | `4,116 B` | `3,297 B` | **`2,582 B`** | `BITCOS_SPARSE` |
| `90%` | `4,116 B` | `3,297 B` | **`2,274 B`** | `BITCOS_SPARSE` |

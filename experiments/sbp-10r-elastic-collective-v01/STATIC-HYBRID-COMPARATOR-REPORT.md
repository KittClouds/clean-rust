# OPTIMIZED STATIC HYBRID COMPARATOR REPORT (`Stage C4–C5`)

- **K=4 DEV static hybrid mask:** `[1, 1, 1, 0]`; **K=8 DEV static hybrid mask:** `[1, 1, 1, 1, 1, 1, 0, 0]` (equipped with the exact same dynamic EDF scheduler & inquiry/recovery).
- **Where Static Hybrid Suffices (`density_0.5_stationary` at K=8):** `optimized_static_hybrid` achieves `0.00254` vs `efo_candidate` `0.00250` (stationary guard intact!).
- **Where Selective Local Adaptive Gains (`K8_localized_density_crossover`):** `efo_candidate` (`0.00349`) beats `optimized_static_hybrid` (`0.00406`) by **`+0.00057/step`** (Fam 95% CI `[0.00025, 0.00089]`) and beats `global_ccor` (`0.05333`) by **`+0.04984/step`** (Fam CI `[0.04828, 0.05140]`).
- **Where Uniform Faults Yield Null Gain (`fixed_count_uniform_cap2`):** `efo_candidate` (`0.01353`) yields zero gain over `optimized_static_hybrid` (`0.01289`).

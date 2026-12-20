# THE ELASTIC COLLECTIVE GRAND CHALLENGE (`Stage E`, `K=8`, `T=500`, `120` paired eps/family)

- **DEV Calibrated Fixed Modes:** `fixed_plus_inquiry=[0, 0, 0, 0, 0, 0, 0, 0]`, `optimized_static_hybrid=[0, 0, 0, 0, 0, 0, 0, 0]`.
- **Diagnostic Offline DP on `E2_localized_crossover` (n=24):** `0.00964/step` (offline oracle diagnostic only).

## 1. Gate Disposition (`A`–`G`)
- **Gate A (Zero Hard/Cap Violations):** `True`
- **Gate B (Non-Inferiority `<= 0.02`):** `True` (`cov_upper=-0.18231`, `worst_upper=-0.23142`)
- **Gate C (`E1` Stationarity Guard `<= +0.02`):** `True` (`delta=+0.00016`, `upper=+0.00025`)
- **Gate D (`E2` vs Strongest Fixed `fixed_plus_inquiry`):** **`True`** (`+0.03249/step`, **`+58.55%`**, Fam CI `[0.03137, 0.03361]`)
- **Gate E (`E2` vs Simple Local Adaptive):** **`True`** (`+0.02889/step`, **`+55.68%`**, Fam CI `[0.0279, 0.02987]`)
- **Gate F (`E2` Locality `mig_bytes` `>= 20%` vs Streaming Global):** **`False`** (`-30.10%` vs streaming, `-133226.67%` vs CCOR)
- **Gate G (Blocked & Rapid Fallback Integrity):** **`True`** (`E5 cov=0.7950`, `E3 cov=0.9435`, zero cap violations)

## 2. Full Family x Policy Table
| Family | Policy | Step Loss | Valid Cov | Joint Succ | Worst Role | Prot Err | Unseen Stale | Cap Viol | Peak B | Switches | Mig Bytes |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `E1_stationary` | `dev_best_fixed` | `0.01670` | `0.9359` | `0.9416` | `0.9170` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E1_stationary` | `fixed_plus_inquiry` | `0.00810` | `0.9836` | `0.9850` | `0.9724` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E1_stationary` | `optimized_static_hybrid` | `0.00810` | `0.9836` | `0.9850` | `0.9724` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E1_stationary` | `simple_local_adaptive` | `0.04808` | `0.8971` | `0.9062` | `0.8737` | `0.0000` | `0` | `0` | `1616` | `366.79` | `46949.3` |
| `E1_stationary` | `global_ccor` | `0.00810` | `0.9836` | `0.9850` | `0.9724` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E1_stationary` | `streaming_global` | `0.00810` | `0.9836` | `0.9850` | `0.9724` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E1_stationary` | `efo_candidate` | `0.00826` | `0.9834` | `0.9849` | `0.9722` | `0.0000` | `0` | `0` | `1280` | `0.68` | `87.5` |
| `E1_stationary` | `sham` | `0.00825` | `0.9836` | `0.9850` | `0.9724` | `0.0000` | `0` | `0` | `944` | `0.00` | `1024.0` |
| `E2_localized_crossover` | `dev_best_fixed` | `0.06227` | `0.7476` | `0.7705` | `0.6790` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E2_localized_crossover` | `fixed_plus_inquiry` | `0.05549` | `0.7853` | `0.8047` | `0.7172` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E2_localized_crossover` | `optimized_static_hybrid` | `0.05549` | `0.7853` | `0.8047` | `0.7172` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E2_localized_crossover` | `simple_local_adaptive` | `0.05189` | `0.9140` | `0.9193` | `0.8917` | `0.0000` | `152` | `0` | `1616` | `302.40` | `38707.2` |
| `E2_localized_crossover` | `global_ccor` | `0.05567` | `0.7853` | `0.8047` | `0.7172` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E2_localized_crossover` | `streaming_global` | `0.04527` | `0.9879` | `0.9865` | `0.9724` | `0.0000` | `148` | `0` | `1392` | `1.00` | `1024.0` |
| `E2_localized_crossover` | `efo_candidate` | `0.02300` | `0.9712` | `0.9715` | `0.9525` | `0.0000` | `140` | `0` | `1448` | `10.41` | `1332.3` |
| `E2_localized_crossover` | `sham` | `0.05564` | `0.7853` | `0.8047` | `0.7172` | `0.0000` | `0` | `0` | `944` | `0.00` | `1024.0` |
| `E3_rapid_oscillation` | `dev_best_fixed` | `0.07316` | `0.7036` | `0.7307` | `0.6748` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E3_rapid_oscillation` | `fixed_plus_inquiry` | `0.06736` | `0.7366` | `0.7606` | `0.7099` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E3_rapid_oscillation` | `optimized_static_hybrid` | `0.06736` | `0.7366` | `0.7606` | `0.7099` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E3_rapid_oscillation` | `simple_local_adaptive` | `0.07350` | `0.8390` | `0.8513` | `0.8094` | `0.0000` | `145` | `0` | `1616` | `501.37` | `64174.9` |
| `E3_rapid_oscillation` | `global_ccor` | `0.06761` | `0.7366` | `0.7606` | `0.7099` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E3_rapid_oscillation` | `streaming_global` | `0.06110` | `0.9487` | `0.9508` | `0.9259` | `0.0000` | `157` | `0` | `1616` | `5.42` | `5555.2` |
| `E3_rapid_oscillation` | `efo_candidate` | `0.06175` | `0.9435` | `0.9461` | `0.9161` | `0.0000` | `152` | `0` | `1616` | `34.28` | `4388.3` |
| `E3_rapid_oscillation` | `sham` | `0.06751` | `0.7366` | `0.7606` | `0.7099` | `0.0000` | `0` | `0` | `944` | `0.00` | `1024.0` |
| `E4_shared_global_coupled` | `dev_best_fixed` | `0.09246` | `0.6242` | `0.6588` | `0.5860` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E4_shared_global_coupled` | `fixed_plus_inquiry` | `0.08677` | `0.6559` | `0.6875` | `0.6191` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E4_shared_global_coupled` | `optimized_static_hybrid` | `0.08677` | `0.6559` | `0.6875` | `0.6191` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E4_shared_global_coupled` | `simple_local_adaptive` | `0.08702` | `0.6559` | `0.6875` | `0.6191` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E4_shared_global_coupled` | `global_ccor` | `0.08686` | `0.6559` | `0.6875` | `0.6191` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E4_shared_global_coupled` | `streaming_global` | `0.03114` | `0.9697` | `0.9686` | `0.9505` | `0.0000` | `230` | `0` | `1616` | `2.01` | `2056.5` |
| `E4_shared_global_coupled` | `efo_candidate` | `0.03293` | `0.9632` | `0.9628` | `0.9423` | `0.0000` | `225` | `0` | `1616` | `2.00` | `2048.0` |
| `E4_shared_global_coupled` | `sham` | `0.08692` | `0.6559` | `0.6875` | `0.6191` | `0.0000` | `0` | `0` | `944` | `0.00` | `1024.0` |
| `E5_blocked_tight_cap` | `dev_best_fixed` | `0.06013` | `0.7568` | `0.7786` | `0.2917` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E5_blocked_tight_cap` | `fixed_plus_inquiry` | `0.05326` | `0.7950` | `0.8134` | `0.3052` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E5_blocked_tight_cap` | `optimized_static_hybrid` | `0.05326` | `0.7950` | `0.8134` | `0.3052` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E5_blocked_tight_cap` | `simple_local_adaptive` | `0.05350` | `0.7950` | `0.8134` | `0.3052` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E5_blocked_tight_cap` | `global_ccor` | `0.05343` | `0.7950` | `0.8134` | `0.3052` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E5_blocked_tight_cap` | `streaming_global` | `0.05343` | `0.7950` | `0.8134` | `0.3052` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E5_blocked_tight_cap` | `efo_candidate` | `0.05343` | `0.7950` | `0.8134` | `0.3052` | `0.0000` | `0` | `0` | `944` | `0.00` | `0.0` |
| `E5_blocked_tight_cap` | `sham` | `0.05341` | `0.7950` | `0.8134` | `0.3052` | `0.0000` | `0` | `0` | `944` | `0.00` | `1024.0` |

# MIGRATION-COST-LEDGER · FIREFLY XII (`SBP-10 Stage D4 & D7`)

All transitions transform real retained state, charge migration loss (`c_mig = 0.25`), require live overlap `src + dst <= 8192 B`, and never use free shadow copies.

| Regime (`T=500`) | Policy | Switches | Mean Mig Bytes | Total Mig Cost | Total Policy Loss |
| --- | --- | ---: | ---: | ---: | ---: |
| `stationary_sparse` | `best_DEV_fixed` | 0.00 | 0.0 | 0.00 | 6.97 |
| `stationary_sparse` | `instant_switch` | 11.00 | 39424.0 | 2.75 | 5.14 |
| `stationary_sparse` | `threshold_switch` | 10.62 | 38080.0 | 2.65 | 5.20 |
| `stationary_sparse` | `hysteresis_switch` | 0.00 | 0.0 | 0.00 | 8.97 |
| `stationary_sparse` | `CCOR_regulator` | 7.48 | 26820.3 | 1.87 | 7.25 |
| `stationary_sparse` | `sham_reorg` | 0.00 | 24320.0 | 0.00 | 9.47 |
| `slow_crossover` | `best_DEV_fixed` | 0.00 | 0.0 | 0.00 | 19.33 |
| `slow_crossover` | `instant_switch` | 92.14 | 387637.1 | 23.04 | 38.71 |
| `slow_crossover` | `threshold_switch` | 10.62 | 40787.7 | 2.65 | 20.26 |
| `slow_crossover` | `hysteresis_switch` | 0.00 | 0.0 | 0.00 | 21.33 |
| `slow_crossover` | `CCOR_regulator` | 4.21 | 15131.2 | 1.05 | 22.15 |
| `slow_crossover` | `sham_reorg` | 0.00 | 24320.0 | 0.00 | 21.83 |
| `rapid_oscillation` | `best_DEV_fixed` | 0.00 | 0.0 | 0.00 | 18.73 |
| `rapid_oscillation` | `instant_switch` | 120.51 | 472737.1 | 30.13 | 45.16 |
| `rapid_oscillation` | `threshold_switch` | 56.64 | 208887.7 | 14.16 | 40.40 |
| `rapid_oscillation` | `hysteresis_switch` | 0.00 | 0.0 | 0.00 | 20.73 |
| `rapid_oscillation` | `CCOR_regulator` | 1.88 | 6804.3 | 0.47 | 23.26 |
| `rapid_oscillation` | `sham_reorg` | 0.00 | 24320.0 | 0.00 | 21.23 |
| `deceptive_telemetry` | `best_DEV_fixed` | 0.00 | 0.0 | 0.00 | 6.84 |
| `deceptive_telemetry` | `instant_switch` | 46.50 | 197904.0 | 11.62 | 14.71 |
| `deceptive_telemetry` | `threshold_switch` | 41.20 | 175347.2 | 10.30 | 15.08 |
| `deceptive_telemetry` | `hysteresis_switch` | 0.00 | 0.0 | 0.00 | 8.84 |
| `deceptive_telemetry` | `CCOR_regulator` | 1.00 | 3584.0 | 0.25 | 9.09 |
| `deceptive_telemetry` | `sham_reorg` | 0.00 | 24320.0 | 0.00 | 9.34 |

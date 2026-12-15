# PARETO AND LIFECYCLE COST ATLAS (`SBP-14`)

## Stage E2 Primary Burst Lifecycle Cost vs Accuracy & Coverage
| Arm | Total Cost/Req | Valid Cov | Ident Acc | LogOps | I/O Bytes | Hot ByteTicks | Cold ByteTicks |
|---|---:|---:|---:|---:|---:|---:|---:|
| adaptive_opportunity_controller | 0.23235 | 1.0000 | 1.0000 | 4385.8 | 6384.8 | 31994.0 | 487424.0 |
| cold_basis | 0.37576 | 1.0000 | 1.0000 | 9540.5 | 12288.0 | 0.0 | 574464.0 |
| cold_compiled | 0.28683 | 1.0000 | 1.0000 | 4404.6 | 11936.0 | 0.0 | 487424.0 |
| lfu | 0.28911 | 1.0000 | 1.0000 | 4233.0 | 5363.2 | 110305.1 | 487424.0 |
| lru | 0.28916 | 1.0000 | 1.0000 | 4233.1 | 5366.4 | 110305.1 | 487424.0 |
| raw_solve | 2.36960 | 1.0000 | 1.0000 | 102229.4 | 50880.0 | 0.0 | 417792.0 |
| static_hot | 0.29949 | 1.0000 | 1.0000 | 4218.4 | 5527.7 | 118784.0 | 487424.0 |
| threshold_breakeven | 0.26246 | 1.0000 | 1.0000 | 4235.1 | 5952.8 | 72890.4 | 487424.0 |

## Stage D2 Whole-Lifecycle Net Value (`Age 16 + 1-Attempt Guard`)
| Arm | Mixed MSE | Preserved A MSE | Rollbacks | Net Cost | Net Advantage vs Native |
|---|---:|---:|---:|---:|---:|
| full_reset_diag | 0.25551 | 1.00327 | 0 | 1.20878 | -0.84676 |
| native | 0.18262 | 0.22936 | 0 | 0.36203 | +0.00000 |
| random_renewal | 0.16491 | 0.21509 | 45 | 0.37955 | -0.01752 |
| selective_renewal | 0.15810 | 0.20701 | 0 | 0.36322 | -0.00120 |
| sham | 0.18262 | 0.22936 | 0 | 0.36203 | +0.00000 |

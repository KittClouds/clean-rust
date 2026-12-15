# ORDINARY COMPARATOR LEDGER (`Stage E2 Resource Vector`)

| Arm | Cost/Req | LogOps | IO Bytes | Hot ByteTicks | Cold ByteTicks | Labels | Hot Peak B |
|---|---:|---:|---:|---:|---:|---:|---:|
| raw_solve | 2.36960 | 102229.4 | 50880.0 | 0.0 | 417792.0 | 1.00 | 0 |
| cold_compiled | 0.28683 | 4404.6 | 11936.0 | 0.0 | 487424.0 | 1.00 | 0 |
| cold_basis | 0.37576 | 9540.5 | 12288.0 | 0.0 | 574464.0 | 1.00 | 0 |
| static_hot | 0.29949 | 4218.4 | 5527.7 | 118784.0 | 487424.0 | 1.00 | 464 |
| lru | 0.28916 | 4233.1 | 5366.4 | 110305.1 | 487424.0 | 1.00 | 464 |
| lfu | 0.28911 | 4233.0 | 5363.2 | 110305.1 | 487424.0 | 1.00 | 464 |
| threshold_breakeven | 0.26246 | 4235.1 | 5952.8 | 72890.4 | 487424.0 | 1.00 | 464 |
| adaptive_opportunity_controller | 0.23235 | 4385.8 | 6384.8 | 31994.0 | 487424.0 | 1.00 | 272 |

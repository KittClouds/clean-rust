# STARVATION-AND-PROGRESS-LEDGER · FIREFLY XII (`SBP-10 Stage C1`)

| Policy (`K=2, cap=1`) | Throughput | Collisions | R0 Done | R1 Done | Max Wait R1 | Starvation | Deadlock |
| --- | ---: | ---: | ---: | ---: | ---: | --- | --- |
| `uncoordinated_claims` | 0.00 | 1.00 | 0 | 0 | 100 | True | False |
| `mutual_deferral` | 0.00 | 0.00 | 0 | 0 | 100 | True | True |
| `fixed_priority_r0` | 1.00 | 0.00 | 100 | 0 | 100 | True | False |
| `round_robin` | 1.00 | 0.00 | 50 | 50 | 1 | False | False |
| `explicit_token` | 1.00 | 0.00 | 50 | 50 | 1 | False | False |
| `centralized_exact` | 1.00 | 0.00 | 50 | 50 | 1 | False | False |

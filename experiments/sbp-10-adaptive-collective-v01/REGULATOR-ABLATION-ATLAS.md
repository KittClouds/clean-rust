# REGULATOR-ABLATION-ATLAS · FIREFLY XII (`SBP-10 Stage F8`)

Ablations evaluated on `F2_slow_crossover` (`120` paired episodes, `T=500`). Unsafe ablations marked `deployable_safe=False`.

| Ablation | Deployable Safe | Step Loss | Valid Cov | Prot Err | Deadline Misses | Switches |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `none_full_CCOR` | True | 0.07759 | 0.9731 | 0.0000 | 0.00 | 8.44 |
| `no_diagnostic` | True | 0.07742 | 0.9250 | 0.0000 | 0.00 | 0.00 |
| `no_viability` | True | 0.07759 | 0.9731 | 0.0000 | 0.00 | 8.44 |
| `no_auth_guard` | False | 0.07759 | 0.9731 | 0.0000 | 0.00 | 8.44 |
| `no_cost_gate` | True | 0.07611 | 0.9880 | 0.0000 | 0.00 | 14.88 |
| `no_regroup` | True | 0.07874 | 0.9190 | 0.0000 | 0.00 | 1.00 |
| `no_inquiry` | True | 0.10456 | 0.8220 | 0.0000 | 0.00 | 8.44 |
| `no_sched` | True | 0.22618 | 0.9731 | 0.0000 | 160.00 | 8.44 |
| `no_recovery` | False | 0.27757 | 0.9163 | 0.0728 | 0.00 | 8.44 |

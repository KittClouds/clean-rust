# COMPARATOR LEDGER (`SBP-10R` Paired Evidence Summary)

| Comparison Scope | Target Policy | Baseline Policy | Target Loss | Baseline Loss | Mean Gain (`Fam 95% CI`) | Migration Bytes Delta | Verdict |
|---|---|---|---:|---:|---|---|---|
| `Stage E2_localized_crossover` | `efo_candidate` | `fixed_plus_inquiry` | `0.02300` | `0.05549` | `+0.03249` (`[0.03137, 0.03361]`) | `1332.3` vs `0.0` | **`Gate D=True`** |
| `Stage E2_localized_crossover` | `efo_candidate` | `simple_local_adaptive` | `0.02300` | `0.05189` | `+0.02889` (`[0.0279, 0.02987]`) | `1332.3` vs `38707.2` | **`Gate E=True`** |
| `Stage E2_localized_crossover` | `efo_candidate` | `streaming_global` | `0.02300` | `0.04527` | `+0.02227` (`[0.02174, 0.0228]`) | `-30.1%` bytes | **`Gate F=False`** |
| `Stage E1_stationary` | `efo_candidate` | `fixed_plus_inquiry` | `0.00826` | `0.00810` | `delta=+0.00016` (`upper=+0.00025`) | `87.5` switches=`0.68` | **`Gate C=True`** |
| `Stage E4_shared_global_coupled` | `efo_candidate` | `streaming_global` | `0.03293` | `0.03114` | Coupled closure `|cl|=8` collapses local to global | `2048.0` vs `2056.5` | Matched closure parity |

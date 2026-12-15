# COMPARATOR-LEDGER · FIREFLY XII (`SBP-10`)

| Stage / Regime | Candidate | Strongest Deployable Comparator | Metric Delta | Gate Disposition |
| --- | --- | --- | ---: | --- |
| `Stage D` (`slow_crossover`) | `CCOR_regulator` (`22.15`) | `best_DEV_fixed` (`M2_grouped_cow`, `19.33`) | `+2.82` loss (`-0.0056/step`) | Strong fixed beats noisy adaptation |
| `Stage E` (`2x2 Org x Probe`) | `E11_adaptive_plus_probe` (`0.0749`) | `E00` (`0.1141`) / `E10` (`0.0799`) | `+0.0392` joint (`+0.0117` inter) | Both reorg & probe needed when orthogonal bottlenecks combine |
| `Stage E2` (`XI Conflict Cliff`) | `2_reorg_same_info` (`0.0509`) | `1_xi_baseline` (`0.0509`) | `0.0000` (`cov=0.6471`) | Mode switching solves 0% of missing-evidence conflicts |
| `Stage F` (`F1_stationary`) | `CCOR_candidate` (`0.00542`) | `fixed_plus_inquiry` (`0.00461`) | `+0.00081` extra loss | Passes `<= +0.02` stationary guard vs `fixed_best_sched` (`0.01406`) |
| `Stage F` (`F2_slow_crossover`) | `CCOR_candidate` (`0.07759`) | `fixed_plus_inquiry` (`0.07375`) | **`-5.20%` (`-0.00384/step`)** | **`6D` Engineering Advantage Gate: `FAIL`** (Fixed `M2 + inquiry + EDF` wins) |
| `Stage F` (`F2_slow_crossover`) | `CCOR_candidate` (`0.07759`) | `simple_adaptive_plus_inquiry` (`0.07753`) | **`-0.07%` (`-0.00006/step`)** | Ties simple adaptive + inquiry (cuts switches `25.08 -> 8.44`) |
| `Stage F` (`F3_rapid_conflict`) | `CCOR_candidate` (`0.08385`) | `fixed_plus_inquiry` (`0.07639`) | `-9.77%` (`81.83 -> 14.38 -> 0` sw) | Preserves VII `W07`: beats thrashing, still loses to `0`-switch fixed |

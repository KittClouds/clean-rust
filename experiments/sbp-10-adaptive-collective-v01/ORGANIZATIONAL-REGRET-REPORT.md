# ORGANIZATIONAL-REGRET-REPORT · FIREFLY XII (`SBP-10 Stage D7`)

`DEV`-selected fixed baseline: `M2_grouped_cow`, dwell hysteresis `tau_hist = 10` (`120` paired episodes/regime across `5` families).

| Regime | Best Hindsight Fixed | CCOR Loss | CCOR Regret | Instant Regret | Best DEV Fixed Regret | CCOR vs DEV-Fixed Step Gain (Ep CI / Fam Range) |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| `stationary_sparse` | 3.62 | 7.25 | +3.63 | +1.52 | +3.35 | `-0.0006` (Ep [-0.0009, -0.0002], Fam [-0.0010, +0.0001]) |
| `slow_crossover` | 19.33 | 22.15 | +2.82 | +19.37 | +0.00 | `-0.0056` (Ep [-0.0061, -0.0052], Fam [-0.0069, -0.0043]) |
| `rapid_oscillation` | 18.73 | 23.26 | +4.52 | +26.43 | +0.00 | `-0.0090` (Ep [-0.0095, -0.0086], Fam [-0.0104, -0.0083]) |
| `deceptive_telemetry` | 6.84 | 9.09 | +2.25 | +7.88 | +0.00 | `-0.0045` (Ep [-0.0045, -0.0045], Fam [-0.0045, -0.0045]) |

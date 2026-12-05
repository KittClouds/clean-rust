# WRITE-CONFLICT-GRAPH · FIREFLY XI (`SBP-09 Stage B4`)

| Case | Cosine(r_0, r_last) | Simultaneous Opposite Write Feasible | Edge Disposition |
| --- | ---: | --- | --- |
| `ortho_m8_d32_priv0` | +0.0000 | True | `SAFE_COEXISTENT` |
| `corr09_m8_d32_priv0` | +0.9000 | True | `SAFE_COEXISTENT` |
| `corr099_m8_d32_priv0` | +0.9900 | True | `SAFE_COEXISTENT` |
| `low_energy_m8_d32_rare` | +0.0000 | True | `FRAGILE_HIGH_NORM` |
| `shared_common_m8_d32` | +0.9000 | True | `SAFE_COEXISTENT` |
| `overcomplete_m64_d32_read_vs_write` | +0.3951 | False | `CONFLICT_INFEASIBLE` |
| `duplicate_contradictory_m8_d32` | +1.0000 | False | `CONFLICT_INFEASIBLE` |
| `explicit_noop` | +0.5000 | True | `SAFE_COEXISTENT` |

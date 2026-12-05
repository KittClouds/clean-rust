# CAUSAL PLASTICITY RESTORATION ATLAS (`Stage B3 · Age 500 Clones`)

- **Gate C2 Selective Restoration Qualified:** `False` (native `0.50990` vs selective `0.50631`).

| Phi | Intervention | Fresh K=32 MSE | Gain vs Native | Old Function Drift | Anchor Drift | Rollbacks |
|---|---|---:|---:|---:|---:|---:|
| relu | native | 0.50990 | +0.00000 | 0.00000 | 0.00e+00 | 0 |
| relu | opt_reset | 0.50990 | +0.00000 | 0.00000 | 0.00e+00 | 0 |
| relu | selective_renewal | 0.50631 | +0.00359 | 0.00036 | 0.00e+00 | 0 |
| relu | random_renewal | 0.50981 | +0.00010 | 0.00176 | 0.00e+00 | 3 |
| relu | full_reset_diag | nan | +nan | 0.54198 | nan | 0 |
| tanh | native | 0.24179 | +0.00000 | 0.00000 | 0.00e+00 | 0 |
| tanh | opt_reset | 0.24179 | +0.00000 | 0.00000 | 0.00e+00 | 0 |
| tanh | selective_renewal | 0.23213 | +0.00966 | 0.00002 | 0.00e+00 | 0 |
| tanh | random_renewal | 0.24186 | -0.00008 | 0.00250 | 0.00e+00 | 0 |
| tanh | full_reset_diag | 0.23902 | +0.00277 | 0.43643 | 0.00e+00 | 0 |

# CONDITIONING REFERENCE LEDGER (`Stage A2`)

Exact verification of full-batch SPD quadratic `H = diag(1, kappa)`, `eta_opt = 2/(1 + kappa)`, worst-case contraction `rho = (kappa - 1)/(kappa + 1)`:

| kappa | eta_opt | rho_pred | measured_ratio_1 | max_abs_err | single_sample_stoch_step1 | Pass |
|---:|---:|---:|---:|---:|---:|:---:|
| 1 | 1.00000000 | 0.00000000 | 0.00000000 | 0.00e+00 | 1.00000000 | True |
| 10 | 0.18181818 | 0.81818182 | 0.81818182 | 2.22e-16 | 0.83814041 | True |
| 100 | 0.01980198 | 0.98019802 | 0.98019802 | 2.22e-16 | 0.98039802 | True |
| 1000 | 0.00199800 | 0.99800200 | 0.99800200 | 2.22e-16 | 0.99800400 | True |

# Trajectory Drift & Covariance Decomposition (`C1`, `C2`)

Exact identity verified to `< 1e-12` across all horizons (`T in [1..500]`): `E||D_T||^2 = sum E||eps_t||^2 + 2 sum_{s<t} E<eps_s, eps_t>`.
Scaling exponents (`D_T ~ T^alpha`, fit over `T=10..500`):
- `uncorrelated_random_walk`: `alpha = 0.823` (near `0.5` diffusion when noise zero-mean uncorrelated)
- `systematic_directional_bias`: `alpha = 0.8985` (super-diffusive `~1.0` linear blowup driven by positive cross-covariance)
- `closed_loop_state_feedback`: `alpha = 0.2145` (damped/reanchored trajectory under closed-loop state-pull)

| Regime | T | E||D_T||^2 | Diag Sum | Cross Cov Sum | Cross Frac | True Readout Drift | Noisy Probe Drift |
|---|---:|---:|---:|---:|---:|---:|---:|
| uncorrelated_random_walk | 1 | 0.00029 | 0.00029 | 0.00000 | 0.000 | 0.0145 | 0.0396 |
| uncorrelated_random_walk | 10 | 0.00136 | 0.00111 | 0.00025 | 0.184 | 0.0352 | 0.0454 |
| uncorrelated_random_walk | 50 | 0.01206 | 0.00509 | 0.00697 | 0.578 | 0.1075 | 0.1282 |
| uncorrelated_random_walk | 100 | 0.03880 | 0.00998 | 0.02881 | 0.743 | 0.1946 | 0.2461 |
| uncorrelated_random_walk | 500 | 0.77298 | 0.04870 | 0.72428 | 0.937 | 0.8772 | 1.2858 |
| systematic_directional_bias | 1 | 0.00036 | 0.00036 | 0.00000 | 0.000 | 0.0166 | 0.0427 |
| systematic_directional_bias | 10 | 0.00148 | 0.00108 | 0.00040 | 0.269 | 0.0361 | 0.0461 |
| systematic_directional_bias | 50 | 0.02023 | 0.00468 | 0.01555 | 0.768 | 0.1338 | 0.1545 |
| systematic_directional_bias | 100 | 0.07132 | 0.00905 | 0.06226 | 0.873 | 0.2515 | 0.2861 |
| systematic_directional_bias | 500 | 1.66365 | 0.04463 | 1.61902 | 0.973 | 1.2131 | 1.6489 |
| closed_loop_state_feedback | 1 | 0.00085 | 0.00085 | 0.00000 | 0.000 | 0.0279 | 0.0482 |
| closed_loop_state_feedback | 10 | 0.00240 | 0.00174 | 0.00065 | 0.274 | 0.0471 | 0.0573 |
| closed_loop_state_feedback | 50 | 0.00975 | 0.00510 | 0.00465 | 0.477 | 0.0955 | 0.1012 |
| closed_loop_state_feedback | 100 | 0.01195 | 0.00849 | 0.00346 | 0.289 | 0.1057 | 0.1076 |
| closed_loop_state_feedback | 500 | 0.01311 | 0.03586 | -0.02275 | -1.735 | 0.1099 | 0.1103 |

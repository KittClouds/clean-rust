# ROBUST FEEDBACK FRONTIER (`Stage C4 · d=16, K=64`)

- **Gate C (`flip_p0.25` vs strongest ordinary `clipped_nlms`):** `PASS=True` (`trimmed_ridge=0.02321` vs `clipped_nlms=0.40616`, abs `+0.38295`, rel `94.3%`, df=4 CI `[0.31435, 0.45156]`, clean NI diff `-0.000581`).

| Cell | frozen_zero | ols_rls | nlms | clipped_nlms | signed_fw | huber_irls | trimmed_ridge | subset_oracle_diag |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| clean | 1.0016 | 0.0006 | 0.0482 | 0.0643 | 0.4031 | 0.0000 | 0.0000 | 0.0000 |
| gaussian_0.1 | 1.0016 | 0.0041 | 0.0525 | 0.0690 | 0.4174 | 0.0037 | 0.0083 | 0.0037 |
| flip_p0.10 | 1.0016 | 0.1660 | 0.2276 | 0.1597 | 0.4879 | 0.0216 | 0.0000 | 0.0000 |
| flip_p0.25 | 1.0016 | 0.4906 | 0.5563 | 0.4062 | 0.7451 | 0.1280 | 0.0232 | 0.0000 |
| high_leverage_topq_flip | 1.0016 | 0.8034 | 0.5562 | 0.3295 | 0.7569 | 0.2695 | 0.0935 | 0.0000 |
| bias_0.5 | 1.0016 | 0.0830 | 0.1394 | 0.1749 | 0.6285 | 0.1216 | 0.3077 | 0.0872 |

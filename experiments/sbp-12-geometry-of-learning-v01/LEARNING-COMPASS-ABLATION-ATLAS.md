# LEARNING COMPASS ABLATION ATLAS (`Stage E`)

## Primary Contrasts Across E2 Clean & E3 Corrupt
- **Geometry Gain (`fact_dc_rob_proj` vs `fact_plain_rob_proj` on E3):** `0.88435 -> 0.86042` (`diff = +0.02393`).
- **Credit Gain (`fact_dc_rob_proj` vs `fact_dc_unif_proj` on E3):** `1.94354 -> 0.86042` (`diff = +1.08313`).
- **Protection Gain (`fact_dc_rob_proj` vs `fact_dc_rob_unc` on E3):** exact anchor max abs error drops `0.3579 -> 0.00e+00`.
- **E4 Delayed Gen-Switch (`120` eps, flush 8, stale + dup guards):** `gsl_compass = 0.55884` vs `plain_fd_proj = 3901.860808`, `frozen_w0 = 0.97840`.

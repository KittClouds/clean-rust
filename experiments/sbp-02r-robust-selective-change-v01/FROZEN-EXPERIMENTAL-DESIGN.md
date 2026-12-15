# Frozen Experimental Design (`sbp-02r-robust-selective-change-v01`)

**Freeze Status:** Preregistered BEFORE running Stage B/C fresh stochastic DEV comparisons. No outcome-triggered sample additions; any follow-up tuning uses separate fresh seed families (`DEVELOP` vs `EVAL` split).

## 1. Stage Gate Order
- **Gate A:** Stage A audit completes first (`STAGE-A-DISPOSITION.json`). Any comparison touched by unresolved `D4`, `1024 B`/`8192 B`, or `CE-09` defects stays blocked until closed cleanly.

## 2. Fresh Generator Families (`DEV`, Disjoint from SBP-02 `[101,202,303]` & `[42,1042,2042]`)
Core stochastic sweeps run **5 independent seeds x 24 paired episodes/seed = 120 paired episodes per condition** (`seed_list = [501, 602, 703, 804, 905]` for DEV primary evaluation; pilot verification uses separate seeds `[311, 312]`; hillclimbing if any uses `[411, 412, 413]`):
- `FAM_A_iso_moderate`: `d=16, m=10, rho_pair=0.88`, remaining keys `0.30*q0 + 0.95*qi`, isotropic noise `sigma in {0.0, 0.05, 0.10, 0.15}`.
- `FAM_B_hard_near_collinear`: `d=16, m=10, rho_pair=0.95` (high noise-amplification ridge), `sigma in {0.03, 0.08, 0.12}`.
- `FAM_C_collective_span`: `d=16, m=10`, target near span of 8 orthonormal protected keys (`r_norm in {0.015, 0.12, 0.35}`), testing pairwise-cos blindness vs collective rank.
- `FAM_D_infeasible_overlap`: colliding pair (`rho=0.985`, `eta=0.12`) where balls intersect (`tau=0.25, ell=0.25`).
- `FAM_E_temporal_sequences`: `T in {1, 10, 50, 100, 500}` across fixed vs drifting noisy probes, i.i.d. vs correlated/biased noise, no-ops vs small legitimate revisions (`||dv|| in {0.0, 0.08, 0.15, 0.25, 0.50, 1.20}`), alternating correlated targets, and old-map/reversal trajectories.

## 3. Stage B Mechanism Comparators (`R00..R10`)
- `R00_noop`: Zero update (`u=0`, `coverage=0`).
- `R01_naive_delta`: `u = khat_j` (ordinary rank-1 Hebbian/delta).
- `R02_ordinary_ridge`: `u_beta = (Khat Khat^T + beta I)^{-1} khat_j` (`beta=0.10`).
- `R03_normalized_ridge`: `u_c = u_beta / (khat_j^T u_beta)` (`beta=0.10`; baseline only, NOT claimed novel).
- `R04_exact_dual`: Unregularized min-norm pseudoinverse on `Khat` (`u = r_hat / ||r_hat||^2`).
- `R05_scalar_shrunk_dual`: `u = alpha * r_hat / ||r_hat||^2` matched to ridge target gain.
- `R06_directional_cov_penalty`: Anisotropic covariance-weighted dual `min_{u^T khat_j = 1} u^T (Khat_- Khat_-^T + sigma^2 m I + C_dir) u`.
- `R07_robust_socp_strict`: Exact Euclidean-ball worst-case SOCP (`|u^T khat_j - 1| + eta_j||u|| <= tau`, `|u^T khat_i| + eta_i||u|| <= ell`, `||u|| <= U_max`), abstaining cleanly when `INFEASIBLE`.
- `R08_robust_socp_soft_fallback`: SOCP when feasible with `(tau=0.25, ell=0.25)`; if infeasible, relaxed-ell SOCP or safe damped direction vs explicit defer gate.
- `R09_norm_capped_dual`: Effort-capped regularized dual (`||u|| <= U_max`).
- `R10_diagnostic_clean_oracle`: Uses `K_clean` & `j*` (separate oracle ceiling ONLY).

## 4. Preregistered Engineering Candidate Gate (Non-Universal Heuristic)
A candidate robust policy clears the exploratory engineering gate in a regime iff (vs strongest matched simple baseline `R02`/`R03`/`R04`/`R09`):
- Protected `L_mean` reduced by `>= 20%` (or `<= +0.005` margin when baseline `L_mean < 1e-4`),
- Mean `E_target <= baseline_E_target + 0.02`,
- Mean `||u|| <= 1.10 * baseline_||u||`,
- `commitment_coverage >= baseline_coverage - 0.02` (unless separate risk-coverage defer comparison),
- Paired 95% CI excludes `0` on primary protected reduction without tail blowup.

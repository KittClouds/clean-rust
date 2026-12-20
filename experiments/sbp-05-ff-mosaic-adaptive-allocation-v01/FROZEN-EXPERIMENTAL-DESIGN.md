# Frozen Experimental Design (`sbp-05-ff-mosaic-adaptive-allocation-v01`)

**Freeze Status:** Locked BEFORE running Stages A–D.

## 1. Structurally Distinct `DEV` vs `EVAL` Generator Families
- **`DEV_CAL_FAM` (`[1601, 1602, 1603]`):** Rademacher sparse projections & uniform transition blocks (used strictly if tuning calibration constants).
- **`EVAL_PRIMARY_FAM` (`5` seeds `[1701, 1802, 1903, 2004, 2105] x 24 = 120` paired episodes/cell):** Haar orthogonal QR subspaces, skewed Zipf exponents, correlated supersession bursts, abrupt/oscillating regime phases (`T in {200, 1000}`, dwell `H in {10, 50, 200}`).

## 2. Gated Evaluation Sequence
- **Stage 0:** Reconcile ALL 10 Section 5.1 items (`HISTORICAL-SCIENTIFIC-ADDENDUM.md`), verify order-reversal across actual Stage A/B/C policies, verify `.nbytes` array dtype accounting parity, verify 10-field oracle isolation.
- **Stage A (`M2R`):** Candidate-set authority `A00..A07` across `N in {32, 128}`, `b/N in {0.125, 0.25, 0.5}`, `rho in {0.90, 0.95, 0.99}`, `sigma in {0.0, 0.08, 0.16, 0.24}`, `T in {100, 500}`, public vs delayed vs unavailable feedback, plus union bound verification (`sum alpha_t`).
- **Stage B (`M5c`):** Exhaustive `N=8` authority conversions (`D_old <= D_new`, `2^m - 1`), safe forgetting/ABA epochs, 9 staged migration lifecycle scenarios (`interrupted`, `rollback with new supersession`), and minimal quality-gated write-back (`400 B` + quality) vs `M3 (616 B)` vs `M6 (652 B)`.
- **Stage C (`M5a / M5b`):** 8-mode frozen configuration bank across `B in {2048, 4096, 8192}`, `peak in {1x B, 2x B}`, budget shrinks, 12 workload regimes (`stationary`, `Zipf`, `scan`, `abrupt`, `recurring`, `drift`, `oscillating below/above H*`, etc.), comparing `C00..C10` with zero free recovery and exact `L_T` & regret `R_T`.
- **Stage D (`M4R`):** Exact weighted anchor verification (`X* = [M Q^(1/2)]_r Q^(-1/2)`), comparator bank (`int8`, `ordinary SVD`, `weighted SVD`, `direct snapshot`, `full-precision diag`) across dominant/low-variance/revoked/reissued directions with displaced opportunity-cost accounting.

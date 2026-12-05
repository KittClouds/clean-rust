# FAST-WEIGHT-UPDATE-PARITY · `fpi-00-plastic-interface-0b-v01` (PILOT)

**Authorization:** `TRAIN_ONLY_PILOT` (`Qualification: HOLD`)  
**Seed:** `20261204` · **Width:** `W = 64` · **Within-Event Ticks:** `T_within = 4`

## 1. Exact Coordinate, Residual Contraction & Edge Guard Verification (`PILOT-01` & `PILOT-02`)
- **Single-Operand Parity ($z \equiv a \equiv k$):** Read path `u_p = P_{t, q_ctx} @ z_{t, tau}` and update path `outer(e_post - Q_c z_src, z_src)` consume the exact same normalized final-tick operand `z_src`.
- **Empirical Norm Ranges (`32` fixture worlds, `1920` feedback updates):**
  - `||z_src||_2`: min = `1.0`, p05 = `1.0`, mean = `1.0`, max = `1.0`.
  - `||e_post||_2`: min = `1.97581`, mean = `2.33848`, max = `4.0` (`<= 4.0`).
  - Realized `||Delta P||_F`: min = `0.05945`, mean = `0.4107`, max = `1.20437`.
  - Post-clip `||P||_F`: mean = `1.93535`, max = `3.78782` (`clip_hits = 0`, freq = `0.0`).
- **Algebraic Residual Contraction Before Projection:** Max discrepancy against `||res_after|| = (1 - beta) ||res_before||` was **`4.8e-07`**.
- **Edge-Case Safety (`z=0, 1e-6, NaN, Inf`):** All 4 degenerate operands bypassed update cleanly with byte-identical SHA-256 parity (`786ad43b59740074... == 786ad43b59740074...`).
- **Non-Target Context Block Integrity:** Verified `100%` byte-level SHA-256 preservation on `(1 - target_ctx)` across all `384` timing worlds (`True`).

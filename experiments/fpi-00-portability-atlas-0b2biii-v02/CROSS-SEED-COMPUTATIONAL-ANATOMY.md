# Cross-Seed Computational Anatomy

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## 1. Paired Support Trajectory Comparison (`Z`, `E_post`, `P_end`)

Captured cleanly over `Pop_A_ALIGN_FIT` (`629` episodes $\times$ `8` support steps = `5,032` paired steps per seed) and `ALIGN_CHECK` (`120` episodes $\times$ `8` = `960` steps), stored in [`PAIRED-SUPPORT-ACQUISITION-TRACES.jsonl`](file:///c:/code%20land/clean-rust/experiments/fpi-00-portability-atlas-0b2biii-v02/PAIRED-SUPPORT-ACQUISITION-TRACES.jsonl).

- **Linear Kernel CKA (across identical `(rule, support_step)` pairs):**
  - Pre-core query/support latent `Z`: **`0.5201`** (moderate shared structure, far from `1.0`).
  - Post-core plastic output `E_post`: **`0.7960`** (stronger output alignment, yet still non-isometric).
- **Sample-by-Sample Gram Congruence Audit (`512` steps, Gate 04):**
  Under any exact orthogonal change of basis $z_R = G_{\text{in}} z_D$, $e_R = G_{\text{out}} e_D$ ($G \in O(16)$), the sample Gram matrix $X X^T$ is mathematically invariant ($\|X_D X_D^T - X_R X_R^T\|_F = 0$). Empirically:
  - `Z_sample_gram_rel_frob_diff_512` = **`0.713838`** (`71.4%` discrepancy!)
  - `E_sample_gram_rel_frob_diff_512` = **`0.698774`** (`69.9%` discrepancy!)

## 2. Structural Interpretation

The two frozen PlasticCTM seeds (`20261204` and `20261205`) do **not** implement gauge-equivalent internal trajectories differing only by a single orthonormal rotation in $O(16) \times O(16)$. Consequently:
1. Any global `O(16)` rotation leaves irreversible geometric residuals (`~34%–35%` `in_chk`, `~20%` `out_chk`).
2. Conversely, their external linear contrast interfaces $A_s \in \mathbb{R}^{10\times 256}$ both remain full row rank (`rank = 10`, $\kappa \approx 3.6$), creating an exact execution bridge (`G09`) completely independent of internal coordinate congruence.

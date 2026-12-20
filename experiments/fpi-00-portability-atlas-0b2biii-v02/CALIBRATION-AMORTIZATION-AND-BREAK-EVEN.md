# Calibration Amortization and Break-Even

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Under FIREFLY XVI accounting, a cross-seed transport mechanism achieves finite break-even against a baseline only if its amortized asymptotic quality or per-episode marginal cost dominates:

1. **Against Ordinary Exact `GF(3)` RREF Inference:**
   - Exact Gaussian elimination solves all `89` `Pop_C_G_Novel` episodes to **`1.0000` accuracy in `0.078125 CPU-s` total (`~0.88 ms/episode`)** with a **`30 B`** RREF payload and zero training/calibration cost (`no_finite_breakeven_vs_exact_GF3: true`).
   - Therefore, for synthetic `GF(3)` affine tasks, **no neural transport mechanism amortizes favorably against the symbolic incumbent**; Camp III's scientific value is understanding learned substrate portability, not claiming efficiency over exact symbolic arithmetic.
2. **Comparing Neural Mechanisms Against Each Other:**
   - **`G09` vs `G05`:** `G09` eliminates the `3.67 CPU-s` offline trajectory alignment sweep (`Pop A`), carries `0 B` fitted alignment state (needing only read-only donor interface `(A_D, c_D)` = `10,280 B`), and jumps from `0.4150` to `0.6067 / 0.5288` acc immediately at $N=1$.
   - **`G13` vs `G09`:** When recipient plasticity/H1 continuation is not required, `60 B` `R-Soft` (`+ 36 B` `G1`) avoids transmitting `1,024 B` matrices and avoids all `P_max=4.0` rejections (`100%` coverage vs `97.8%`).

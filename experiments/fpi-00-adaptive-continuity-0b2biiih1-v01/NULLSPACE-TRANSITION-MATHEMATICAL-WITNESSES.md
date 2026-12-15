# Nullspace Transition Mathematical Witnesses (`Gate 02`)

**Receipts JSON:** [`NULLSPACE-TRANSITION-VERIFICATION-RECEIPTS.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiih1-v01/NULLSPACE-TRANSITION-VERIFICATION-RECEIPTS.json)  
**Result:** **`12 / 12` Mandatory FP64 Fixtures PASSED**

## 1. Runtime Tensor Layout & Exact Affine Transition

Inspected `fpi_0b1_models.py` (`apply_P_delta_update`): for unclipped updates under fixed `(z_t, e_t, alpha_t)`,

$$P_{t+1} = P_t R_t + B_t, \quad R_t = (1 - \lambda)\left(I - \frac{\alpha_t}{d_t} z_t z_t^\top\right), \quad B_t = \frac{\alpha_t}{d_t} e_t z_t^\top.$$

Because PyTorch / `C_omega` vectorize `P` in **C row-major order** (`p_row = P.reshape(256)`), exact operator vectorization is **$F_t^{(\text{row})} = I_{16} \otimes R_t^\top$** (`err <= 3.55e-15`), whereas column-major textbook $R_t^\top \otimes I_{16}$ disagrees by **`17.5697`**!

## 2. Summary of Verified Fixtures (`12 / 12` PASS)

1. **`F01` Minimal exact `2x2` witness:** Reader observes $P_{11}$ ($1$-based), $N = e_1 e_2^\top$. For $z = \frac{1}{\sqrt{2}}[1,1]^T$, $\delta r^+ = -0.12248775$ (algebraic == numerical to `0.0`); for $z = [0,1]^T$, $\delta r^+ = 0.0$ exact invariant.
2. **`F02` Reader-equivalent states before update:** $A \operatorname{vec}(N)=0 \implies \max|r_1 - r_2| = 3.44\times 10^{-15}$.
3. **`F03` Equivalence preserved after matched update:** $N z = 0 \implies \max|\delta r^+| = 1.39\times 10^{-16}$.
4. **`F04` Equivalence broken by lawful update:** $\|\delta r^+\| = 0.254574$, theorem vs matrix $F_t$ error `3.59e-15`.
5. **`F05/F06` Row-major vs column-major:** `3.55e-15` vs `17.5697`.
6. **`F07/F08` Zero-update & decay-only parity:** `withheld = 0.0`, `eta=0 -> 0.0`, `decay-only = 0.0`.
7. **`F09/F10` Rank-deficient (`rank(O_3)=20 < 40`) & ill-conditioned (`cond = 3.00e9`) direct SVD witnesses.**
8. **`F11` Clipping counterexample:** Starting at `||P||=3.99` yields unclipped `4.012217 > 4.0`, clipped to `4.0` (`dev = 0.012217`).
9. **`F12` Closed-loop state-dependent divergence:** Initial H0 states differ by `3.44e-15`, yet step-0 runtime produces `z_src_diff = 0.976342` and `p_src_diff = 0.583636`!
